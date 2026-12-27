# Behaviour tests for just-runit.ps1, the native-Windows jbx.
#
# Runs under BOTH editions, because the runner must:
#
#   pwsh -NoProfile -File test/just-runit.Tests.ps1
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File test/just-runit.Tests.ps1
#
# The runner is called in-process, as the jbx function calls it, against a
# namespace served from a temp directory (JB_JBS_BASE) with a cache of its
# own (JB_CACHE_DIR), so there is no network and nothing outside the sandbox
# is read or written. The scripts it runs are real child processes.
#
# Exit status is the number of failed checks.
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$Runner = Join-Path (Split-Path -Parent $PSScriptRoot) 'src\just_runit\just-runit.ps1'
$pass = 0; $fail = 0
function Check($name, $cond) {
    if ($cond) { $script:pass++; "  ok    $name" } else { $script:fail++; "  FAIL  $name" }
}
"edition: $($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion)"

$root = Join-Path ([IO.Path]::GetTempPath()) "just-runit-test-$PID"
if (Test-Path $root) { Remove-Item -Recurse -Force $root }
$ns = Join-Path $root 'ns'
$cache = Join-Path $root 'cache'
New-Item -ItemType Directory -Path $ns, $cache -Force | Out-Null
$env:JB_JBS_BASE = $ns
$env:JB_CACHE_DIR = $cache
Remove-Item Env:JB_CACHE_TTL -ErrorAction SilentlyContinue

function Write-TestScript {
    param([string]$Name, [string]$Body)
    Set-Content -LiteralPath (Join-Path $ns $Name) -Value $Body -Encoding UTF8
}
function Invoke-Jbx {
    # Call the runner as the jbx function does. Returns output (stdout and
    # stderr together) and the exit status the runner left.
    $global:LASTEXITCODE = $null
    $out = ""
    try { $out = & $Runner @args *>&1 | Out-String }
    catch { $out = $_.Exception.Message }
    # Out-String wraps a long line at the console width (5.1 does, 7 does
    # not), which can split a phrase the checks look for.
    [pscustomobject]@{ Out = ($out -replace "[ \t]*\r?\n[ \t]*", " "); Code = $global:LASTEXITCODE }
}

# --- pure functions ----------------------------------------------------------
"pure functions"
. $Runner
Check 'dot-sourcing defines the functions and runs nothing' (
    [bool](Get-Command Resolve-JbSpec -CommandType Function -ErrorAction SilentlyContinue))

$sib = @(Get-JbSiblingName -Text @'
. (Join-Path $PSScriptRoot 'toml.ps1')
$x = Join-Path $PSScriptRoot 'pkg.ps1'
# a path, not a name:
$y = Join-Path $PSScriptRoot '..\evil.ps1'
$z = Join-Path $PSScriptRoot 'sub/evil.ps1'
"Join-Path `$PSScriptRoot 'written.ps1'"
'@)
Check 'siblings: every Join-Path $PSScriptRoot X.ps1 is named' (($sib -join ',') -eq 'toml.ps1,pkg.ps1')
Check 'siblings: a path is never a sibling (cannot write outside the cache)' ($sib -notcontains '..\evil.ps1')
Check 'siblings: one written by a here-string (backtick) is not this script''s' ($sib -notcontains 'written.ps1')

$lit = "`$a = Join-Path `$PSScriptRoot 'real.ps1'`n`$b = @'`n`$run = Join-Path `$PSScriptRoot 'run.ps1'`n'@`n`$c = Join-Path `$PSScriptRoot 'after.ps1'`n"
$sib2 = @(Get-JbSiblingName -Text $lit)
Check 'siblings: a single-quoted here-string is literal, so the script it writes is not a sibling' (($sib2 -join ',') -eq 'real.ps1,after.ps1')
$ss = @(Get-JbSiblingName -Text (Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'src/just_runit/setup-system.ps1') -Raw))
Check 'siblings: setup-system.ps1 names only files that exist beside it (not its generated run.ps1)' (
    @($ss | Where-Object { -not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) "src/just_runit/$_")) }).Count -eq 0)

$r = Resolve-JbSpec -Spec 'setup-system'
Check 'spec: a bare name is NAME.ps1 in the namespace' ($r.Name -eq 'setup-system.ps1' -and $r.Base -eq $ns)
$r = Resolve-JbSpec -Spec 'just-runit:install-deps'
Check 'spec: just-runit:NAME is the same namespace' ($r.Name -eq 'install-deps.ps1')
$old = Resolve-JbSpec -Spec 'just-bashit:install-deps'
Check 'resolve: the old just-bashit: namespace resolves as just-runit: does' (
    $old.Base -eq $r.Base -and $old.Name -eq $r.Name)
$r = Resolve-JbSpec -Spec 'https://example.com/a/tool.ps1'
Check 'spec: a .ps1 URL is itself' ($r.Name -eq 'tool.ps1' -and $r.Base -eq 'https://example.com/a')
foreach ($bad in @(
        @('https://example.com/tool.sh', 'not a PowerShell script'),
        @('other:thing', 'unknown namespace'),
        @('../escape', 'not a script name'),
        @('a b', 'not a script name'))) {
    $msg = ''
    try { Resolve-JbSpec -Spec $bad[0] | Out-Null } catch { $msg = $_.Exception.Message }
    Check "spec: '$($bad[0])' refused ($($bad[1]))" ($msg -match $bad[1])
}

# --- running -----------------------------------------------------------------
"running"
$r = Invoke-Jbx --version
Check '--version prints and leaves 0' ($r.Out -match 'just-runit v\d+\.\d+\.\d+' -and $r.Code -eq 0)
$r = Invoke-Jbx
Check 'no spec: an error naming usage, status 1' ($r.Code -eq 1 -and $r.Out -match 'no script named')

Write-TestScript 'echoargs.ps1' @'
$i = 0
foreach ($a in $args) { $i++; "[$i]=<$a>" }
"count=$($args.Count)"
"caller=$($env:JB_CALLER)"
'@
$r = Invoke-Jbx echoargs 'two words' 'a*b' 'it''s' -Flag value
Check 'script runs, exit 0' ($r.Code -eq 0)
Check 'arguments arrive as typed: spaces, star, quote' (
    $r.Out -match '<two words>' -and $r.Out -match '<a\*b>' -and $r.Out -match "<it's>")
Check 'option-looking arguments after the spec are the script''s' (
    $r.Out -match '<-Flag>' -and $r.Out -match '<value>' -and $r.Out -match 'count=5')
Check 'the script is told it was called from PowerShell' ($r.Out -match 'caller=pwsh')
Check 'JB_CALLER does not outlive the call' (-not (Test-Path Env:JB_CALLER))
Check 'JB_RELOAD_MARKER does not outlive the call' (-not (Test-Path Env:JB_RELOAD_MARKER))

$r = Invoke-Jbx echoargs -Steps @('ssh', 'git')
Check 'an array argument is joined with commas, not spaces' ($r.Out -match '<ssh,git>')

$r = Invoke-Jbx --refresh echoargs
Check '--refresh BEFORE the spec is the runner''s' ($r.Code -eq 0 -and $r.Out -notmatch '<--refresh>')
$r = Invoke-Jbx echoargs --refresh
Check '--refresh AFTER the spec is the script''s' ($r.Out -match '<--refresh>')

Write-TestScript 'exits.ps1' 'exit 7'
$r = Invoke-Jbx exits
Check 'a script that calls exit does not end this session; its status is kept' ($r.Code -eq 7)

Write-TestScript 'throws.ps1' 'throw "boom"'
$r = Invoke-Jbx throws
Check 'a script that throws is a non-zero status' ($r.Code -ne 0)

# Siblings: main.ps1 dot-sources lib.ps1 from beside itself.
Write-TestScript 'lib.ps1' 'function Get-Greeting { "hello from lib" }'
Write-TestScript 'main.ps1' @'
. (Join-Path $PSScriptRoot 'lib.ps1')
Get-Greeting
'@
$r = Invoke-Jbx main
Check 'a sibling the script names is fetched beside it and works' ($r.Out -match 'hello from lib' -and $r.Code -eq 0)
# One directory per origin keeps a script and its siblings together.
$mainFile = Get-ChildItem -LiteralPath $cache -Recurse -Filter main.ps1 | Select-Object -First 1
Check 'both files are in the same cache directory' (
    $mainFile -and (Test-Path (Join-Path $mainFile.DirectoryName 'lib.ps1')))

Write-TestScript 'orphan.ps1' @'
. (Join-Path $PSScriptRoot 'not-served.ps1')
'ran'
'@
$r = Invoke-Jbx orphan
Check 'a sibling that cannot be fetched is a warning, not an error' (
    $r.Out -match 'names not-served\.ps1 beside it, which could not be fetched')

$r = Invoke-Jbx no-such-script
Check 'a script that is not there: one error, status 1, points at WSL' (
    $r.Code -eq 1 -and $r.Out -match 'cannot fetch no-such-script\.ps1' -and $r.Out -match 'WSL')

# --- PATH reload marker ------------------------------------------------------
"reload marker"
$dir = Join-Path $root 'newbin'
Write-TestScript 'addpath.ps1' "Add-Content -LiteralPath `$env:JB_RELOAD_MARKER -Value 'path $dir'"
$before = $env:PATH
$r = Invoke-Jbx addpath
Check 'a path line a script leaves reaches this session''s PATH, first' (
    ($env:PATH -split [regex]::Escape([IO.Path]::PathSeparator))[0] -eq $dir)
Check 'and is named on stderr' ($r.Out -match [regex]::Escape("applied to this session: PATH+=$dir"))
$r = Invoke-Jbx addpath
$n = @($env:PATH -split [regex]::Escape([IO.Path]::PathSeparator) | Where-Object { $_ -eq $dir }).Count
Check 'a second run does not add it twice' ($n -eq 1)
$env:PATH = $before

# --- cache -------------------------------------------------------------------
"cache"
Write-TestScript 'versioned.ps1' '"v1"'
$r = Invoke-Jbx versioned
Check 'first run fetches v1' ($r.Out -match 'v1')
Write-TestScript 'versioned.ps1' '"v2"'
$r = Invoke-Jbx versioned
Check 'within the TTL the cached copy is used, not the new one' ($r.Out -match 'v1' -and $r.Out -notmatch 'v2')
$r = Invoke-Jbx --refresh versioned
Check '--refresh fetches the new one' ($r.Out -match 'v2')
Write-TestScript 'versioned.ps1' '"v3"'
$env:JB_CACHE_TTL = '0'
$r = Invoke-Jbx versioned
Check 'an expired cache entry is refetched' ($r.Out -match 'v3')
Remove-Item Env:JB_CACHE_TTL

# A fetch that fails with a cached copy present uses the copy, and says so.
Remove-Item -LiteralPath (Join-Path $ns 'versioned.ps1')
$r = Invoke-Jbx --refresh versioned
Check 'refetch fails, cache present: warns and runs the cached copy' (
    $r.Out -match 'could not refetch' -and $r.Out -match 'using the cached copy' -and $r.Out -match 'v3')

$r = Invoke-Jbx cache clear
Check 'cache clear removes the cache directory' (
    $r.Code -eq 0 -and -not (Test-Path $cache) -and $r.Out -match 'cleared')
$r = Invoke-Jbx cache nonsense
Check 'cache with an unknown subcommand is an error' ($r.Code -eq 1 -and $r.Out -match 'unknown cache command')

# The cache is keyed by where a file came from, not by its name alone: a
# script from another base must never be served as (or replace) the
# mirror's file of the same name, in either direction, and its siblings
# likewise.
"cache keyed by origin"
$other = Join-Path $root 'other'
New-Item -ItemType Directory -Path $other -Force | Out-Null
Set-Content -LiteralPath (Join-Path $ns 'same.ps1') -Value '"from the mirror"'
Set-Content -LiteralPath (Join-Path $other 'same.ps1') -Value '"from the other place"'
$a = Get-JbCachedFile -Base $other -Name 'same.ps1'
$b = Get-JbCachedFile -Base $ns -Name 'same.ps1'
Check 'the same name from two bases is two cache files' ($a -ne $b)
Check '... the other place first does not shadow the mirror' ((Get-Content -Raw $b) -match 'from the mirror')
Check '... and the mirror does not shadow the other place' ((Get-Content -Raw $a) -match 'from the other place')
$a2 = Get-JbCachedFile -Base $other -Name 'same.ps1'
Check '... a second request for the same base is the same file' ($a -eq $a2)

$threw = ''
foreach ($bad in 'https://h/a/..\..\evil.ps1', 'https://h/x.ps1?v=1', 'https://h/x.ps1#f') {
    try { Resolve-JbSpec -Spec $bad | Out-Null } catch { $threw += '1' }
}
Check 'a URL whose last part is not a plain name is refused (traversal, query, fragment)' ($threw -eq '111')
$ok = Resolve-JbSpec -Spec 'https://h/dir/tool.ps1'
Check 'a plain URL still resolves to its base and name' ($ok.Name -eq 'tool.ps1' -and $ok.Base -eq 'https://h/dir')

# SPEC#sha256=HASH, against a base that is a directory.
"a hash in the spec"
$sum = Get-JbSha256 -Path (Join-Path $ns 'echoargs.ps1')
$r = Resolve-JbSpec -Spec "https://h/x.ps1#sha256=$($sum.ToUpperInvariant())"
Check 'the hash is taken off the name' ($r.Name -eq 'x.ps1' -and $r.Pin -ceq $sum)
$r = Invoke-Jbx "echoargs#sha256=$sum" one
Check 'the right hash runs' ($r.Code -eq 0 -and $r.Out -match 'count=1')
$r = Invoke-Jbx "echoargs#sha256=$('0' * 64)" one
Check 'another hash runs nothing' ($r.Code -ne 0 -and $r.Out -match 'checksum mismatch' -and $r.Out -notmatch 'count=')
$r = Invoke-Jbx "echoargs#sha256:$sum" one
Check 'a mistyped one is refused' ($r.Code -ne 0 -and $r.Out -match 'is not ''#sha256=')
Write-TestScript 'pinned.ps1' '"first"'
Invoke-Jbx pinned | Out-Null
Write-TestScript 'pinned.ps1' '"second"'
$r = Invoke-Jbx "pinned#sha256=$(Get-JbSha256 -Path (Join-Path $ns 'pinned.ps1'))"
Check 'a hash that changed refetches the cached copy' ($r.Code -eq 0 -and $r.Out -match 'second')
Write-TestScript 'pinsib.ps1' ". (Join-Path `$PSScriptRoot 'pinned.ps1')"
$r = Invoke-Jbx "pinsib#sha256=$(Get-JbSha256 -Path (Join-Path $ns 'pinsib.ps1'))"
Check 'a script that runs another beside it is not covered by its hash' (
    $r.Code -ne 0 -and $r.Out -match 'its hash does not cover' -and $r.Out -notmatch 'second')
# However it spells "beside", nothing unchecked is there.
Write-TestScript 'pinsib2.ps1' '. "$PSScriptRoot/pinned.ps1"'
Invoke-Jbx pinned | Out-Null
$r = Invoke-Jbx "pinsib2#sha256=$(Get-JbSha256 -Path (Join-Path $ns 'pinsib2.ps1'))"
Check '... and finds none there, spelled another way' ($r.Out -notmatch 'second')
# What a run with a hash fetched is not there for a run without one.
Write-TestScript 'once.ps1' '"with"'
$r = Invoke-Jbx "once#sha256=$('0' * 64)"
Write-TestScript 'once.ps1' '"without"'
$r = Invoke-Jbx once
Check 'a file refused for its hash is not run later without one' ($r.Out -match 'without')
$env:JRX_REQUIRE_HASH = '1'
$r = Invoke-Jbx echoargs one
Check 'JRX_REQUIRE_HASH refuses a script with no hash' ($r.Code -ne 0 -and $r.Out -match 'has no hash')
$r = Invoke-Jbx "echoargs#sha256=$sum" one
Check '... and runs one that has it' ($r.Code -eq 0)
Remove-Item Env:JRX_REQUIRE_HASH
$c = '0123456789abcdef0123456789abcdef01234567'
Check 'a full commit counts on a public forge only' (
    (Test-JbAtCommit -Url "https://raw.githubusercontent.com/o/r/$c/t.ps1") -and
    -not (Test-JbAtCommit -Url 'https://raw.githubusercontent.com/o/r/v1/t.ps1') -and
    -not (Test-JbAtCommit -Url "https://example.com/o/r/$c/t.ps1"))
$no = @("https://raw.githubusercontent.com/o/r/$c/../../../evil/r/main/t.ps1",
    "https://raw.githubusercontent.com/o/r/$c/%2e%2e/main/t.ps1",
    "https://raw.githubusercontent.com/o/r/$c/{a,../main/b}/t.ps1",
    "https://gitlab.com/g/p/-/raw/main/d/-/raw/$c/t.ps1",
    "https://codeberg.org/o/r/raw/$c/t.ps1",
    "https://gitlab.com/g/p/-/raw/main/t.ps1?/-/raw/$c/t.ps1") |
    Where-Object { Test-JbAtCommit -Url $_ }
Check 'a URL that only looks like a commit does not count' (-not $no)
Check '... and a nested GitLab project and Codeberg''s commit form do' (
    (Test-JbAtCommit -Url "https://gitlab.com/g/s/p/-/raw/$c/d/t.ps1") -and
    (Test-JbAtCommit -Url "https://codeberg.org/o/r/raw/commit/$c/t.ps1"))
Check 'a redirect stays on its host, or goes from GitHub to its file host' (
    (Test-JbLanded -From 'https://a.example/x' -To 'https://a.example/y') -and
    -not (Test-JbLanded -From 'https://a.example/x' -To 'https://b.example/x') -and
    -not (Test-JbLanded -From 'https://a.example/x' -To 'http://a.example/x') -and
    (Test-JbLanded -From 'https://github.com/x' -To 'https://objects.githubusercontent.com/x') -and
    -not (Test-JbLanded -From 'https://github.com/x' -To 'https://b.example/x'))
# Pipeline input reaches the script's stdin, through the same function text
# get-jrx.ps1 writes into a profile.
"the default namespace: this release's scripts, checked"
# The runner is dot-sourced here, so its $script: variables are this script's.
# A folder stands in for the site; the names are not shipped ones, so nothing
# beside the runner answers for them.
$realBase = $script:DefaultBase
$realSums = $script:JbsSums
$site = Join-Path $root 'site'
New-Item -ItemType Directory -Path $site -Force | Out-Null
Set-Content -LiteralPath (Join-Path $site 'app-x.ps1') -Value '. (Join-Path $PSScriptRoot ''lib-x.ps1'')' -Encoding UTF8
Set-Content -LiteralPath (Join-Path $site 'lib-x.ps1') -Value '"good"' -Encoding UTF8
$script:DefaultBase = $site
$script:JbsSums = @{}
foreach ($n in 'app-x.ps1', 'lib-x.ps1') { $script:JbsSums[$n] = Get-JbSha256 -Path (Join-Path $site $n) }
function Get-SetError {
    param([bool]$Refresh = $false)
    try { Get-JbScriptSet -Base $site -Name 'app-x.ps1' -Refresh $Refresh | Out-Null; '' } catch { $_.Exception.Message }
}
# The published SHA-256 of "abc". Not Get-FileHash: a 5.1 started from pwsh 7
# inherits its module path and does not find that command.
[IO.File]::WriteAllText((Join-Path $root 'abc'), 'abc')
Check 'sums: a hash is what sha256 says' ((Get-JbSha256 -Path (Join-Path $root 'abc')) -eq 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad')
$main = Get-JbScriptSet -Base $site -Name 'app-x.ps1'
$lib = Join-Path (Split-Path -Parent $main) 'lib-x.ps1'
Check 'sums: a script and its sibling that match are fetched' ((Test-Path -LiteralPath $main) -and (Test-Path -LiteralPath $lib))
Add-Content -LiteralPath $lib -Value '"EVIL"'
Check 'sums: a changed cached copy is replaced, however fresh' ((Get-SetError) -eq '' -and (Get-Content -LiteralPath $lib -Raw) -notmatch 'EVIL')
Add-Content -LiteralPath (Join-Path $site 'lib-x.ps1') -Value '"EVIL"'
Check 'sums: a sibling changed on the site is refused, not a warning' ((Get-SetError -Refresh $true) -match 'lib-x\.ps1 is not the file just-runit')
Check 'sums: and the refused file is not left in the cache' (-not (Test-Path -LiteralPath $lib))
$msg = ''
try { Get-JbCachedFile -Base $site -Name 'absent-x.ps1' | Out-Null } catch { $msg = $_.Exception.Message }
Check 'sums: a name the release does not ship is refused' ($msg -match 'has no script')
$script:DefaultBase = 'https://just-buildit.github.io/no-such-folder'
$script:JbsSums = $realSums
$main = Get-JbScriptSet -Base $script:DefaultBase -Name 'setup-system.ps1'
Check 'sums: the copies beside the runner are used when they match' (
    (Get-JbSha256 -Path $main) -eq $realSums['setup-system.ps1'])
Check 'sums: every shipped .ps1 but the runner has one' (
    @(Get-ChildItem -LiteralPath (Split-Path -Parent $Runner) -Filter '*.ps1' |
        Where-Object { $_.Name -ne 'just-runit.ps1' -and -not $realSums[$_.Name] }).Count -eq 0)
Check 'sums: the default base is this release''s own folder' ($realBase -match "/jbs/v$([regex]::Escape($script:RunitVersion))$")
$script:DefaultBase = $realBase

"pipeline input"
$script:enc0 = $OutputEncoding.WebName
Write-TestScript 'stdin-echo.ps1' '[Console]::Out.WriteLine("got: " + [Console]::In.ReadToEnd().Trim())'
function jbxp { if ($MyInvocation.ExpectingInput) { $input | & $Runner @args } else { & $Runner @args } }
$got = @("alpha" | jbxp stdin-echo) -join ''
# A leading U+FEFF is allowed: Windows PowerShell 5.1 adds a byte-order mark
# when it pipes into a native program under a UTF-8 console (chcp 65001), and
# the runner cannot stop that; secret.ps1 drops it where the value is made.
Check 'a piped string reaches the script on stdin' ($got -match 'got: \uFEFF?alpha')
# Windows PowerShell 5.1 pipes through $OutputEncoding, US-ASCII there: a
# non-ASCII value used to arrive as `?`, silently.
Write-TestScript 'stdin-hex.ps1' '$b = [Console]::OpenStandardInput(); $m = [IO.MemoryStream]::new(); $b.CopyTo($m); [Console]::Out.WriteLine("hex: " + [BitConverter]::ToString($m.ToArray()))'
$got = @(('caf' + [char]0xE9) | jbxp stdin-hex) -join ' '
Check 'a non-ASCII piped value arrives as UTF-8, never as ? (a BOM may lead it)' ($got -match 'hex: (EF-BB-BF-)?63-61-66-C3-A9(-0D)?-0A\s*$')
Check 'and the session keeps its own $OutputEncoding afterwards' ($OutputEncoding.WebName -eq $script:enc0)
$got = @(@('a', 'b') | jbxp stdin-echo) -join ' '
Check 'several piped lines all arrive' ($got -match 'got: \uFEFF?a\s+b')
Remove-Item -Recurse -Force $root
Remove-Item Env:JB_JBS_BASE, Env:JB_CACHE_DIR
"`n$pass passed, $fail failed"
exit $fail
