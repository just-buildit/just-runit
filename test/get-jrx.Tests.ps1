# Behaviour tests for get-jrx.ps1, the native-Windows front door.
#
# Runs under BOTH editions, because the script must (it bootstraps from
# Windows PowerShell 5.1 on a bare machine):
#
#   pwsh -NoProfile -File test/get-jrx.Tests.ps1
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File test/get-jrx.Tests.ps1
#
# It replaces test/get-jb-ps1.bats and test/get-jb-ps1.windows.ps1, which
# pinned a bash-backed design: finding Git for Windows' bash, a driver that
# forwarded arguments through the environment, and uv. None of that exists
# any more; this holds what does.
#
# The install runs through `iex`, the way a user runs it, against a mirror
# served from a temp directory (JB_JBS_BASE) -- the REAL just-runit.ps1,
# copied in -- with the profile (JB_PS_PROFILE), the runner (JB_RUNNER_DIR)
# and the cache (JB_CACHE_DIR) all in the sandbox. No network, no real
# profile, no winget (JB_WINGET is empty). jbx is then called through the
# profile function it installed, so the whole path a user takes is covered.
#
# Exit status is the number of failed checks.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingInvokeExpression', '',
    Justification = 'iex is the user-facing install path under test')]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$Src = Join-Path (Split-Path -Parent $PSScriptRoot) 'src\just_runit'
$GetJb = Join-Path $Src 'get-jrx.ps1'
$pass = 0; $fail = 0
function Check($name, $cond) {
    if ($cond) { $script:pass++; "  ok    $name" } else { $script:fail++; "  FAIL  $name" }
}
"edition: $($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion)"

$root = Join-Path ([IO.Path]::GetTempPath()) "get-jb-test-$PID"
if (Test-Path $root) { Remove-Item -Recurse -Force $root }
$ns = Join-Path $root 'ns'
New-Item -ItemType Directory -Path $ns -Force | Out-Null

# --- pure functions ----------------------------------------------------------
"pure functions"
. $GetJb
Check 'dot-sourcing defines the functions and installs nothing' (
    (@('Merge-JbProfileBlock', 'Get-JbProfileBlock', 'Install-JustBashit', 'Install-JbRunner') |
        Where-Object { Get-Command $_ -CommandType Function -ErrorAction SilentlyContinue }).Count -eq 4)
Check 'no bash machinery is left to find or run' (
    -not (Get-Command Find-GitBash, Find-JbBash, Get-JbDriverText -ErrorAction SilentlyContinue))
$text = Get-Content -Raw -LiteralPath $GetJb
# Its old driver is named once in code, to remove it.
Check 'the script never names the bash it used to drive' (
    $text -notmatch 'JB_BASH|JB_PS_ARG|Git\\bin\\bash' -and ([regex]::Matches($text, "'jbx-ps\.sh'")).Count -eq 1)

$sh = Get-Content -Raw (Join-Path $Src 'pkg.sh')
$shFlags = ([regex]::Match($sh, '(?s)_WINGET_INSTALL_FLAGS=\((.*?)\)').Groups[1].Value -split '\s+') |
    Where-Object { $_ }
Check 'winget flags equal pkg.sh _WINGET_INSTALL_FLAGS' (((Get-JbWingetFlag) -join ' ') -eq ($shFlags -join ' '))

$a = Merge-JbProfileBlock -Existing @('Set-Alias ll ls', '') -Body @('v1')
$b = Merge-JbProfileBlock -Existing $a -Body @('v2')
Check 'the profile block keeps the user lines and replaces itself' (
    ($b -join '|') -eq 'Set-Alias ll ls||# >>> just-runit get-jrx.ps1 >>>|v2|# <<< just-runit get-jrx.ps1 <<<')
$msg = ''
try { Merge-JbProfileBlock -Existing ($a + $a) -Body @('y') | Out-Null } catch { $msg = $_.Exception.Message }
Check 'a profile with two blocks is refused, not guessed at' ($msg -match 'Refusing to guess')

# A profile that cannot be read is never written (#202): a OneDrive online-only
# file whose provider is gone holds content that may live only in the cloud.
# No runner can make a real placeholder, so Read-JbProfile -- the one read --
# is replaced by one that fails the way the cloud read does.
function Test-Unreadable {
    param([string]$Message, [int]$HResult)
    $pa = Join-Path $root 'a.ps1'; $pb = Join-Path $root 'b.ps1'
    Remove-Item $pa, $pb -ErrorAction SilentlyContinue
    Set-Content -LiteralPath $pa -Value 'keep me'
    $script:JbTestErr = New-Object IO.IOException($Message, $HResult)
    Set-Item Function:\Read-JbProfile { throw $script:JbTestErr }
    $warn = @()
    $skipped = Write-JbProfileAll -Path $pa, $pb -Body @('x') 3>&1 6>&1 | ForEach-Object {
        if ($_ -is [Management.Automation.WarningRecord]) { $warn += $_.Message } elseif ($_ -is [string]) { $_ }
    }
    [pscustomobject]@{ A = $pa; B = $pb; Warn = ($warn -join ' '); Skipped = @($skipped) }
}
$r = Test-Unreadable -Message 'The cloud provider is not running.' -HResult -2147024534
Check 'an unreadable OneDrive profile is named as such' (
    $r.Warn -match 'online-only OneDrive file and OneDrive is not running' -and $r.Warn -match 'recover it from onedrive\.com')
Check '... and is left exactly as it was' ((Get-Content -LiteralPath $r.A -Raw).Trim() -eq 'keep me')
Check '... while the other profile is written' ((Get-Content -LiteralPath $r.B -Raw) -match '>>> just-runit get-jrx\.ps1')
Check '... and the skipped one is returned for the caller to fail on' ($r.Skipped -contains $r.A)
$r = Test-Unreadable -Message 'boom' -HResult -2147024864
Check 'any other read failure is named generically, file untouched' (
    $r.Warn -match 'could not be read \(boom\)' -and $r.Warn -notmatch 'OneDrive' -and
    (Get-Content -LiteralPath $r.A -Raw).Trim() -eq 'keep me')

. $GetJb   # restore the real Read-JbProfile the unreadable tests replaced
# A profile with no BOM that is not valid UTF-8 is ANSI (5.1's Set-Content
# default). Its own lines must come back byte for byte, not as U+FFFD.
$ansi = Join-Path $root 'ansi.ps1'
$bytes = [byte[]](0x23, 0x20, 0x63, 0x61, 0x66, 0xE9, 0x0D, 0x0A)   # "# caf" + 0xE9, Latin-1
[IO.File]::WriteAllBytes($ansi, $bytes)
$why = Write-JbProfile -Path $ansi -Body @('x')
$after = [IO.File]::ReadAllBytes($ansi)
Check 'an ANSI profile is written, not refused' (-not $why)
Check '... and its own bytes survive (no U+FFFD)' (
    ($after[0..7] -join ',') -eq ($bytes -join ',') -and -not (($after -join ',') -match '239,191,189'))

# A begin marker with no end is a hand edit: reported and skipped like an
# unreadable profile, not thrown out of the run before the others are written.
$broken = Join-Path $root 'broken.ps1'; $fine = Join-Path $root 'fine.ps1'
Set-Content -LiteralPath $broken -Value @('keep', '# >>> just-runit get-jrx.ps1 >>>', 'orphan')
Remove-Item $fine -ErrorAction SilentlyContinue
$skippedAll = @(Write-JbProfileAll -Path $broken, $fine -Body @('x') 3>$null 6>$null)
Check 'a begin with no end: that profile is skipped and returned' ($skippedAll -contains $broken)
Check '... left untouched' ((Get-Content -LiteralPath $broken) -join '|' -eq 'keep|# >>> just-runit get-jrx.ps1 >>>|orphan')
Check '... and the other profile is still written' ((Test-Path $fine) -and (Get-Content -Raw $fine) -match '>>> just-runit')
$block = Get-JbProfileBlock -Runner "C:\it's here\just-runit.ps1"
$parseErrors = $null
[void][Management.Automation.Language.Parser]::ParseInput(($block -join "`n"), [ref]$null, [ref]$parseErrors)
Check 'the block parses, with a quote in the runner path' ($parseErrors.Count -eq 0)
$runnerQ = "'C:\it''s here\just-runit.ps1'"
$want = foreach ($n in 'jrx', 'jbx', 'just-runit') {
    'function global:' + $n + ' { if ($MyInvocation.ExpectingInput) { $input | & ' + $runnerQ + ' @args } else { & ' + $runnerQ + ' @args } }'
}
Check 'the block defines jrx, jbx and just-runit as one-line calls to the runner, forwarding pipeline input' (
    @($block | Where-Object { $_ -in $want }).Count -eq 3)

# --- the whole install, through iex ------------------------------------------
"install"
Copy-Item -LiteralPath (Join-Path $Src 'just-runit.ps1') -Destination $ns
Set-Content -LiteralPath (Join-Path $ns 'hello.ps1') -Encoding UTF8 -Value @'
$i = 0
foreach ($a in $args) { $i++; "[$i]=<$a>" }
'@
Set-Content -LiteralPath (Join-Path $ns 'exits.ps1') -Encoding UTF8 -Value 'exit 5'

$profileA = Join-Path $root 'profile.ps1'
$env:JB_JBS_BASE = $ns
$env:JB_RUNNER_DIR = Join-Path $root 'runner'
$env:JB_CACHE_DIR = Join-Path $root 'cache'
$env:JB_PS_PROFILE = $profileA
$env:JB_WINGET = ''
$out = ''
$err = ''
try { $out = Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-String } catch { $err = $_.Exception.Message }
Check 'iex installs without error' ($err -eq '')
Check 'iex defined the jbx function' ([bool](Get-Command jbx -CommandType Function -ErrorAction SilentlyContinue))
Check 'iex defined the jrx function' ([bool](Get-Command jrx -CommandType Function -ErrorAction SilentlyContinue))
Check 'iex defined the just-runit function' ([bool](Get-Command just-runit -CommandType Function -ErrorAction SilentlyContinue))
Check 'iex left no helper behind' (-not (Get-Command Install-JustBashit, Merge-JbProfileBlock -ErrorAction SilentlyContinue))
Check 'just-runit.ps1 is installed where JB_RUNNER_DIR says' (Test-Path (Join-Path $env:JB_RUNNER_DIR 'just-runit.ps1'))
Check 'the profile has exactly one block' (
    @(Select-String -LiteralPath $profileA -Pattern '^# >>> just-runit get-jrx\.ps1 >>>').Count -eq 1)
Check 'the install proved itself with just-runit --version' ($out -match 'just-runit v\d+\.\d+\.\d+')

$global:LASTEXITCODE = $null
$o = jbx hello 'two words' 'a*b' -Flag value *>&1 | Out-String
Check 'jbx runs a script through the profile function, exit 0' ($global:LASTEXITCODE -eq 0)
Check 'arguments arrive as typed (spaces, star, a flag-looking word)' (
    $o -match '<two words>' -and $o -match '<a\*b>' -and $o -match '<-Flag>' -and $o -match '<value>')
$o = jrx hello 'two words' *>&1 | Out-String
Check 'jrx runs a script through its profile function too' ($global:LASTEXITCODE -eq 0 -and $o -match '<two words>')
$o = jbx hello -Steps ssh, git *>&1 | Out-String
Check 'an unquoted a,b arrives as one argument a,b' ($o -match '<ssh,git>')
jbx exits *>&1 | Out-Null
Check 'a script''s exit status reaches $LASTEXITCODE' ($global:LASTEXITCODE -eq 5)
Check 'a script that exits does not end this session' ($true)
$global:LASTEXITCODE = $null
$caught = ''
try { jbx nonesuch *>&1 | Out-Null } catch { $caught = $_.Exception.Message }
Check 'a script that is not served is one error naming it, and a non-zero status' (
    $caught -match 'cannot fetch nonesuch\.ps1' -and $global:LASTEXITCODE -ne 0)

# Re-running is how you update: one block, not two.
Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null
Check 're-run keeps ONE block' (
    @(Select-String -LiteralPath $profileA -Pattern '^# >>> just-runit get-jrx\.ps1 >>>').Count -eq 1)

# A new session that loads the profile has jbx.
$hostExe = (Get-Process -Id $PID).Path
$newSession = & $hostExe -NoProfile -ExecutionPolicy Bypass -Command ". '$profileA'; jbx --version" 2>&1 | Out-String
Check 'a new session that loads the profile has jbx' ($newSession -match 'just-runit v\d+\.\d+\.\d+')

# Under a policy that blocks scripts the session cannot load the runner, so
# the closing just-runit --version throws PSSecurityException -- and with
# Get-ExecutionPolicy answering nothing (5.1 started from a parent whose
# PSModulePath puts pwsh 7's first) the install must still end on the advice,
# not on the raw exception. The child runs with -ExecutionPolicy Restricted
# and Get-ExecutionPolicy shadowed to return $null.
$cmd = "function Get-ExecutionPolicy { `$null }; Get-Content -Raw -LiteralPath '$GetJb' | Invoke-Expression"
$o = & $hostExe -NoProfile -ExecutionPolicy Restricted -Command $cmd 2>&1 | Out-String
$o = $o -replace "[ \t]*\r?\n[ \t]*", ' '
Check 'a policy that blocks the runner: the install ends on the advice, exit 0' (
    $LASTEXITCODE -eq 0 -and $o -match 'blocks the runner' -and $o -match 'Set-ExecutionPolicy -Scope CurrentUser RemoteSigned')
Check '... not on a raw PSSecurityException' ($o -notmatch 'running scripts is disabled')
# An existing profile keeps the user's own lines.
Set-Content -LiteralPath $profileA -Value @('Set-Alias ll Get-ChildItem', 'function mine { 42 }')
Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null
$kept = Get-Content -LiteralPath $profileA
Check 'an existing profile keeps the user''s own lines above the block' (
    $kept[0] -eq 'Set-Alias ll Get-ChildItem' -and $kept[1] -eq 'function mine { 42 }')

# A machine a release up to 0.25 set up: its block under the old markers, its
# runner in %LOCALAPPDATA%\just-bashit. Everything redirected to a sandbox.
$lad = Join-Path $root 'lad'; $oldDir = Join-Path $lad 'just-bashit'; $oldRunner = Join-Path $oldDir 'just-runit.ps1'
$oldDriver = Join-Path $oldDir 'jbx-ps.sh'
$newRunner = Join-Path (Join-Path $lad 'just-runit') 'just-runit.ps1'
$savedLad = $env:LOCALAPPDATA; $savedDir = $env:JB_RUNNER_DIR
$env:LOCALAPPDATA = $lad; Remove-Item Env:JB_RUNNER_DIR
function Initialize-OldInstall {
    New-Item -ItemType Directory -Force -Path $oldDir | Out-Null
    Set-Content -LiteralPath $oldRunner -Value '# old runner'
    Set-Content -LiteralPath $oldDriver -Value '# old driver'
    Set-Content -LiteralPath $profileA -Value @('mine above', '# >>> just-bashit get-jb.ps1 >>>',
        "function global:jbx { & '$oldRunner' @args }", '# <<< just-bashit get-jb.ps1 <<<', 'mine below')
}
Initialize-OldInstall
$o = Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-String
$after = @(Get-Content -LiteralPath $profileA)
Check 'old install: its block is replaced, the user lines kept' (
    ($after[0..1] -join '|') -eq 'mine above|mine below' -and -not ($after -match 'just-bashit') -and
    @($after -eq '# >>> just-runit get-jrx.ps1 >>>').Count -eq 1)
Check 'old install: the runner is in just-runit, the old directory gone' ((Test-Path $newRunner) -and -not (Test-Path $oldDir))
# 0.26.0 took the runner and left the driver: a second run finishes it.
New-Item -ItemType Directory -Force -Path $oldDir | Out-Null
Set-Content -LiteralPath $oldDriver -Value '# old driver'
Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null
Check 'old install: a driver left alone goes too, and the directory with it' (-not (Test-Path $oldDir))
Initialize-OldInstall
Set-Content -LiteralPath (Join-Path $oldDir 'mine.txt') -Value 'x'
Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null
Check 'old install: a file that is not ours stays, the runner goes' (
    (Test-Path (Join-Path $oldDir 'mine.txt')) -and -not (Test-Path $oldRunner))
Initialize-OldInstall
$also = Join-Path $root 'also.ps1'
Set-Content -LiteralPath $also -Value "function global:mine { & '$oldRunner' @args }"
$env:JB_PS_PROFILE = $profileA + [IO.Path]::PathSeparator + $also
$o = Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-String
Check 'old install: the runner stays while a profile still calls it' (
    (Test-Path $oldRunner) -and -not (Test-Path $oldDriver) -and $o -match 'still calls it')
$env:JB_PS_PROFILE = $profileA
$env:JB_RUNNER_DIR = $savedDir
Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null
Check 'old install: JB_RUNNER_DIR names the place, so nothing else is touched' (Test-Path $oldRunner)
if ($savedLad) { $env:LOCALAPPDATA = $savedLad } else { Remove-Item Env:LOCALAPPDATA }

# The whole install with ONE profile locked against reading (FileShare.None,
# an IOException at the read, as the cloud read raises): the other profile and
# this session's jbx are still set up, and the run then fails naming the one
# it skipped.
$lockedP = Join-Path $root 'locked.ps1'; $openP = Join-Path $root 'open.ps1'
Set-Content -LiteralPath $lockedP -Value 'precious'
$env:JB_PS_PROFILE = $lockedP + [IO.Path]::PathSeparator + $openP
$fs = [IO.File]::Open($lockedP, 'Open', 'Read', 'None')
$failure = ''
try {
    try { Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null } catch { $failure = $_.Exception.Message }
} finally { $fs.Dispose() }
Check 'an unreadable profile fails the run, naming it' ($failure -match 'NOT added to' -and $failure -match [regex]::Escape($lockedP))
Check '... after the rest: the other profile is written' ((Get-Content -Raw -LiteralPath $openP) -match '>>> just-runit get-jrx\.ps1')
Check '... and the locked one is untouched' ((Get-Content -LiteralPath $lockedP -Raw).Trim() -eq 'precious')
Check '... and this session still has a working jbx' ([bool](Get-Command jbx -CommandType Function -ErrorAction SilentlyContinue))

# A runner that cannot be downloaded is one error naming the URL, and the
# working runner already installed is NOT replaced by half a file.
$env:JB_PS_PROFILE = $profileA
$runnerFile = Join-Path $env:JB_RUNNER_DIR 'just-runit.ps1'
function Get-Sha([string]$p) { [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([IO.File]::ReadAllBytes($p))) }
$before = Get-Sha $runnerFile
$env:JB_JBS_BASE = Join-Path $root 'does-not-exist'
$failure = ''
try { Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null } catch { $failure = $_.Exception.Message }
Check 'a runner that cannot be fetched: one error naming where' ($failure -match 'could not download' -and $failure -match 'just-runit\.ps1')
Check '... and the installed runner is untouched' ((Get-Sha $runnerFile) -eq $before)
Check '... and no half-written file is left beside it' (-not (Test-Path ($runnerFile + '.new')))

# A release and a hash that were asked for: that file, or no change.
$pin = Join-Path $root 'pin'
New-Item -ItemType Directory -Force (Join-Path $pin 'v9.8.7') | Out-Null
$served = Join-Path $pin 'v9.8.7\just-runit.ps1'
$text = [IO.File]::ReadAllText((Join-Path $Src 'just-runit.ps1')) -replace "(?m)^(\`$script:RunitVersion = )'[^']*'", "`$1'9.8.7'"
[IO.File]::WriteAllText($served, $text)
New-Item -ItemType Directory -Force (Join-Path $pin 'v9.8.6') | Out-Null
Copy-Item -LiteralPath $served -Destination (Join-Path $pin 'v9.8.6\just-runit.ps1')
$want = (Get-Sha $served) -replace '-', ''
$env:JB_JBS_BASE = $pin
$env:JRX_VERSION = '9.8.7'
foreach ($case in @(
        @('another hash is refused', ('0' * 64), 'not the file JRX_SHA256 names'),
        @('a hash that is not one is refused', 'abc', 'not a SHA-256'))) {
    $env:JRX_SHA256 = $case[1]
    $failure = ''
    try { Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null } catch { $failure = $_.Exception.Message }
    Check $case[0] ($failure -match $case[2])
    Check '... and the installed runner is untouched' ((Get-Sha $runnerFile) -eq $before)
    Check '... with nothing left beside it' (-not (Test-Path ($runnerFile + '.new')))
}
$env:JRX_SHA256 = $want.ToLowerInvariant()
Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null
Check 'the release and hash asked for are installed' ((Get-Sha $runnerFile) -eq (Get-Sha $served))
$env:JRX_VERSION = '9.8.6'
Remove-Item Env:JRX_SHA256
$failure = ''
try { Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null } catch { $failure = $_.Exception.Message }
Check 'a release that serves another version is refused' ($failure -match 'it is v9.8.7, not v9.8.6')
$env:JRX_VERSION = '../evil'
$failure = ''
try { Get-Content -Raw -LiteralPath $GetJb | Invoke-Expression *>&1 | Out-Null } catch { $failure = $_.Exception.Message }
Check 'a version that is not one is refused' ($failure -match 'not a version')

foreach ($f in 'jrx', 'jbx', 'just-runit') { Remove-Item "Function:\$f" -ErrorAction SilentlyContinue }
foreach ($e in 'JRX_VERSION', 'JRX_SHA256', 'JB_JBS_BASE', 'JB_RUNNER_DIR', 'JB_CACHE_DIR', 'JB_PS_PROFILE', 'JB_WINGET') {
    Remove-Item "Env:$e" -ErrorAction SilentlyContinue
}
Remove-Item -Recurse -Force $root
"`n$pass passed, $fail failed"
exit $fail
