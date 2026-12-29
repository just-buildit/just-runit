#Requires -Version 7.0
# Behaviour tests for toml.ps1, pkg.ps1 and install-deps.ps1.
#
# Everything runs in a temp sandbox with JB_WINGET pointed at a stub and
# JB_VSWHERE at nothing, so no real package is ever installed and no real
# Visual Studio is consulted. Each case that runs the installer does so in a
# CHILD pwsh, because install-deps.ps1 calls `exit`, which would end this
# process.
#
#   pwsh -NoProfile -File test/install-deps.Tests.ps1
#
# Exit status is the number of failed checks, so CI reads it directly.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$Src = Join-Path (Split-Path -Parent $PSScriptRoot) 'src/just_runit'
$Installer = Join-Path $Src 'install-deps.ps1'
$pass = 0; $fail = 0
function Check($name, $cond) {
    if ($cond) { $script:pass++; "  ok    $name" } else { $script:fail++; "  FAIL  $name" }
}

$root = Join-Path ([IO.Path]::GetTempPath()) "install-deps-test-$PID"
if (Test-Path $root) { Remove-Item -Recurse -Force $root }
New-Item -ItemType Directory -Path $root -Force | Out-Null

. (Join-Path $Src 'toml.ps1')
. (Join-Path $Src 'pkg.ps1')

# --- toml.ps1 ---------------------------------------------------------------
"toml.ps1"
$text = @'
# a comment
[tools.install-deps]
groups = ["dev"]   # trailing comment

[dev.winget]
packages = [
    "Kitware.CMake",        # one per line, comment inside
    "Microsoft.VisualStudio.BuildTools",
]
label = "C# is fine"

[dev.winget."Microsoft.VisualStudio.BuildTools"]
vs_requires = ["A.Workload", "B.Component"]

[dev.apt]
packages = ["git"]
'@
$doc = Read-JbToml -Text $text
Check 'multi-line array with comments and trailing comma' (
    (Get-JbTomlArray -Document $doc -Section dev, winget -Key packages) -join ',' -eq
    'Kitware.CMake,Microsoft.VisualStudio.BuildTools')
Check 'quoted segment holding dots is ONE segment' (
    (Get-JbTomlArray -Document $doc -Section dev, winget, 'Microsoft.VisualStudio.BuildTools' `
        -Key vs_requires) -join ',' -eq 'A.Workload,B.Component')
Check 'the same dots read as separators find nothing' (
    @(Get-JbTomlArray -Document $doc -Section dev, winget, Microsoft, VisualStudio, BuildTools `
        -Key vs_requires).Count -eq 0)
Check '# inside a string is not a comment' ($doc[(ConvertTo-JbTomlKey dev, winget)]['label'] -eq 'C# is fine')
Check 'absent table is an empty array, not an error' (
    @(Get-JbTomlArray -Document $doc -Section dev, pacman -Key packages).Count -eq 0)
Check 'absent key is an empty array, not an error' (
    @(Get-JbTomlArray -Document $doc -Section dev, apt -Key nope).Count -eq 0)
Check 'a quoted bare string is read unescaped' (
    (Read-JbToml -Text 'k = "a\"b"')['']['k'] -eq 'a"b')

# The reader must agree with toml.sh on the files this org actually ships.
foreach ($repo in 'just-makeit', 'doppler') {
    $f = Join-Path $HOME "$repo/bootstrap.toml"
    if (-not (Test-Path $f)) { continue }
    $d = Read-JbToml -Path $f
    $w = @(Get-JbTomlArray -Document $d -Section dev, winget -Key packages)
    Check "$repo/bootstrap.toml parses, [dev.winget] read ($($w.Count) ids)" ($d.Count -gt 1)
}

# --- pkg.ps1 ----------------------------------------------------------------
"pkg.ps1"
# The flag list must equal pkg.sh's, and get-jrx.ps1's copy: three spellings
# of one list, held equal here because get-jrx.ps1 cannot source this file.
$sh = Get-Content -Raw (Join-Path $Src 'pkg.sh')
$shFlags = [regex]::Match($sh, '(?s)_WINGET_INSTALL_FLAGS=\((.*?)\)').Groups[1].Value
$shList = $shFlags -split '\s+' | Where-Object { $_ }
Check 'winget flags equal pkg.sh _WINGET_INSTALL_FLAGS' (
    ((Get-JbWingetFlag) -join ' ') -eq ($shList -join ' '))
$gj = Get-Content -Raw (Join-Path $Src 'get-jrx.ps1')
$gjFlags = [regex]::Matches(
    [regex]::Match($gj, '(?s)function Get-JbWingetFlag.*?@\((.*?)\)\s*\}').Groups[1].Value,
    "'([^']+)'") | ForEach-Object { $_.Groups[1].Value }
Check 'winget flags equal get-jrx.ps1 Get-JbWingetFlag' (
    ((Get-JbWingetFlag) -join ' ') -eq ($gjFlags -join ' '))
$env:JB_WINGET = ''
Check 'JB_WINGET set to empty means no winget' (-not (Get-JbWinget))
Remove-Item Env:JB_WINGET

# Install-JbWinget: the bootstrap. A stub installer stands in for the Store.
$fakeWinget = Join-Path $root 'fake-winget.exe'
Set-Content -LiteralPath $fakeWinget -Value 'x'
$script:ranInstaller = 0
$env:JRX_WINGET = $fakeWinget
$env:JB_WINGET = Join-Path $root 'old-winget.exe'
Check 'JRX_WINGET is read ahead of JB_WINGET (#14)' ((Get-JbWinget) -eq $fakeWinget)
Remove-Item Env:JRX_WINGET
$env:JB_WINGET = $fakeWinget
$r = Install-JbWinget -Installer { $script:ranInstaller++ }
Check 'Install-JbWinget: a machine that has winget is left alone' ($r -eq $fakeWinget -and $script:ranInstaller -eq 0)
$env:JB_WINGET = ''
$r = Install-JbWinget -Installer { $script:ranInstaller++; $env:JB_WINGET = $fakeWinget }
Check 'Install-JbWinget: none, so the installer runs and its winget is returned' ($r -eq $fakeWinget -and $script:ranInstaller -eq 1)
$env:JB_WINGET = ''
$r = Install-JbWinget -Installer { throw 'no store here' } 3>$null
Check 'Install-JbWinget: an installer that throws gives nothing, not an error' (-not $r)
# LOCALAPPDATA in the sandbox: a real machine's WindowsApps alias must not answer.
$realLad = $env:LOCALAPPDATA
$env:LOCALAPPDATA = Join-Path $root 'lad'
$env:JB_WINGET = ''
$r = Install-JbWinget -Installer { $script:ranInstaller++ } 3>$null
Check 'Install-JbWinget: an installer that installs nothing gives nothing' (-not $r)
$aliasDir = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps'
New-Item -ItemType Directory -Path $aliasDir -Force | Out-Null
Set-Content -LiteralPath (Join-Path $aliasDir 'winget.exe') -Value 'x'
$env:JB_WINGET = ''
$r = Install-JbWinget -Installer { $script:ranInstaller++ }
Check 'Install-JbWinget: a fresh registration is found at the WindowsApps alias' ($r -eq (Join-Path $aliasDir 'winget.exe'))
$env:LOCALAPPDATA = $realLad
# Which winget, said in one line either way (#37).
$env:JB_WINGET = $fakeWinget
$null = Install-JbWinget -Installer { $script:ranInstaller++ } -InformationVariable said
Check 'Install-JbWinget: says where it found winget' (
    @($said | Where-Object { "$_" -eq "winget: found at $fakeWinget" }).Count -eq 1)
$env:JB_WINGET = ''
$null = Install-JbWinget -Installer { $env:JB_WINGET = $fakeWinget } -InformationVariable said
Check 'Install-JbWinget: says it installed App Installer, and which winget it uses' (
    @($said | Where-Object { "$_" -eq "winget: not on PATH; installed App Installer; using $fakeWinget" }).Count -eq 1)
$env:JB_WINGET = ''
$null = Install-JbWinget -Installer { throw 'no store here' } -InformationVariable said 3>$null
Check 'Install-JbWinget: says nothing about a winget it could not get' (@($said).Count -eq 0)
function Install-JbWingetFromStore { $script:ranStore++ }
$script:ranStore = 0
$env:JB_WINGET = ''
$null = Install-JbWinget
Check 'Install-JbWinget: JB_WINGET set means the real installer is never run' ($script:ranStore -eq 0)
Remove-Item Function:\Install-JbWingetFromStore
Remove-Item Env:JB_WINGET
$gjStore = [regex]::Match($gj, '(?s)function Install-JbWingetFromStore \{.*?\r?\n\}\r?\n').Value
$pkgStore = [regex]::Match((Get-Content -Raw (Join-Path $Src 'pkg.ps1')), '(?s)function Install-JbWingetFromStore \{.*?\r?\n\}\r?\n').Value
Check 'Install-JbWingetFromStore in get-jrx.ps1 equals pkg.ps1 (one body, two files)' (
    $gjStore.Length -gt 200 -and ($gjStore -replace '\r','') -eq ($pkgStore -replace '\r',''))

# The Visual Studio editions and the architecture names: two spellings of
# each list, pkg.ps1's and pkg.sh's, held equal here like the flags above.
function Get-ShArray([string]$Name) {
    [regex]::Match($sh, "(?s)\n$Name=\((.*?)\)").Groups[1].Value -split '\s+' | Where-Object { $_ }
}
Check 'VS editions equal pkg.sh _JB_VS_EDITIONS' (
    ($JbVsEdition -join ' ') -eq ((Get-ShArray _JB_VS_EDITIONS) -join ' ') -and $JbVsEdition.Count -eq 4)
Check 'architecture names equal pkg.sh _JB_ARCHES' (
    ($JbArch -join ' ') -eq ((Get-ShArray _JB_ARCHES) -join ' ') -and $JbArch.Count -eq 2)

# Get-JbVsProduct: the winget id names the one product to probe (#34).
Check 'Get-JbVsProduct: Build Tools, no year' (
    (Get-JbVsProduct Microsoft.VisualStudio.BuildTools) -eq 'Microsoft.VisualStudio.Product.BuildTools')
Check 'Get-JbVsProduct: Enterprise, with a year' (
    (Get-JbVsProduct Microsoft.VisualStudio.2022.Enterprise) -eq 'Microsoft.VisualStudio.Product.Enterprise')
Check 'Get-JbVsProduct: not a Visual Studio edition gives nothing' (
    -not (Get-JbVsProduct Kitware.CMake) -and -not (Get-JbVsProduct Microsoft.VisualStudio.BuildToolsX))

# A vswhere holding two instances, the newest first as -latest picks: an
# Enterprise with the ARM64 tools, and Build Tools with only the workload
# (plus T_BT_HAS, comma-separated). The shape of a Windows on Arm CI image
# whose Enterprise satisfied a requirement placed on Build Tools (#34).
# A .ps1, so it runs wherever pwsh does; every call is logged.
$vsLog = Join-Path $root 'vswhere.log'
$vsStub = Join-Path $root 'vswhere.ps1'
@"
Add-Content -LiteralPath '$vsLog' -Value (`$args -join ' ')
`$products = '*'; `$req = @(); `$mode = ''
foreach (`$a in `$args) {
    if (`$a -eq '-products') { `$mode = 'p' }
    elseif (`$a -eq '-requires') { `$mode = 'r' }
    elseif (`$a -like '-*') { `$mode = '' }
    elseif (`$mode -eq 'p') { `$products = `$a }
    elseif (`$mode -eq 'r') { `$req += `$a }
}
`$wl = 'Microsoft.VisualStudio.Workload.VCTools'
`$arm = 'Microsoft.VisualStudio.Component.VC.Tools.ARM64'
`$bt = @(`$wl) + @(if (`$env:T_BT_HAS) { `$env:T_BT_HAS -split ',' })
`$inst = @(
    @{ P = 'Microsoft.VisualStudio.Product.Enterprise'; Path = 'C:\VS\Enterprise'; Has = @(`$wl, `$arm) },
    @{ P = 'Microsoft.VisualStudio.Product.BuildTools'; Path = 'C:\VS\BuildTools'; Has = `$bt }
)
foreach (`$i in `$inst) {
    if (`$products -ne '*' -and `$products -ne `$i.P) { continue }
    if (@(`$req | Where-Object { `$_ -notin `$i.Has }).Count) { continue }
    `$i.Path
    break
}
exit 0
"@ | Set-Content -LiteralPath $vsStub
$env:JRX_VSWHERE = $vsStub
$armId = 'Microsoft.VisualStudio.Component.VC.Tools.ARM64'
$btProduct = 'Microsoft.VisualStudio.Product.BuildTools'
Check 'Get-JbVsInstance: an Enterprise with the component does not answer for Build Tools' (
    -not (Get-JbVsInstance -Product $btProduct -Require $armId))
Check 'Get-JbVsInstance: the modify target is the Build Tools instance' (
    (Get-JbVsInstance -Product $btProduct) -eq 'C:\VS\BuildTools')
Remove-Item Env:JRX_VSWHERE

# Get-JbHostArch: the OS's architecture, not this process's (#31). An x64
# PowerShell emulated on Windows on Arm has PROCESSOR_ARCHITECTURE=AMD64 in
# its own environment; the machine environment says ARM64.
$savedPa = $env:PROCESSOR_ARCHITECTURE
$env:PROCESSOR_ARCHITECTURE = 'AMD64'
Check 'Get-JbHostArch: an emulated x64 process on ARM64 reports arm64' (
    (Get-JbHostArch -Machine 'ARM64') -eq 'arm64')
Check 'Get-JbHostArch: x64 is x64' ((Get-JbHostArch -Machine 'AMD64') -eq 'x64')
$env:PROCESSOR_ARCHITECTURE = $savedPa

# --- install-deps.ps1 -------------------------------------------------------
"install-deps.ps1"
$deps = Join-Path $root 'bootstrap.toml'
@'
[dev.winget]
packages = ["Kitware.CMake", "Microsoft.VisualStudio.BuildTools"]

[dev.winget."Microsoft.VisualStudio.BuildTools"]
vs_requires = ["Microsoft.VisualStudio.Workload.VCTools",
               "Microsoft.VisualStudio.Component.VC.Llvm.Clang"]

[dev.apt]
packages = ["should-never-appear"]
'@ | Set-Content -LiteralPath $deps

function Invoke-Installer {
    # Run install-deps.ps1 in a child. Returns exit code and ALL output.
    param([string[]]$Arguments, [hashtable]$Environment = @{})
    $saved = @{}
    foreach ($k in $Environment.Keys) {
        $saved[$k] = [Environment]::GetEnvironmentVariable($k)
        [Environment]::SetEnvironmentVariable($k, $Environment[$k])
    }
    try {
        $out = & pwsh -NoProfile -File $Installer @Arguments 2>&1 | Out-String
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }
    } finally {
        # A variable that was unset must come back unset. Passed to .NET,
        # PowerShell turns $null into '', and on Windows that leaves the
        # variable SET and empty: an empty JRX_WINGET then means "no
        # winget" to every later run.
        foreach ($k in $saved.Keys) {
            if ($null -eq $saved[$k]) {
                Remove-Item -LiteralPath "Env:$k" -ErrorAction SilentlyContinue
            } else {
                [Environment]::SetEnvironmentVariable($k, $saved[$k])
            }
        }
    }
}

$r = Invoke-Installer -Arguments '-File', $deps, '-DryRun' -Environment @{ JB_WINGET = ''; JB_VSWHERE = '' }
Check 'dry run: exit 0' ($r.Code -eq 0)
Check 'dry run: bare id line carries the pinned flags' (
    $r.Out -match 'install --id Kitware\.CMake --exact --source winget --silent')
Check 'dry run: vs package gets --override with every --add' (
    $r.Out -match '--override "--quiet --wait --norestart --add Microsoft\.VisualStudio\.Workload\.VCTools --add Microsoft\.VisualStudio\.Component\.VC\.Llvm\.Clang --includeRecommended"')
Check 'dry run: names the setup.exe modify path' ($r.Out -match 'setup\.exe modify')
Check 'dry run: other managers'' tables are never read' ($r.Out -notmatch 'should-never-appear')

$r = Invoke-Installer -Arguments '-File', (Join-Path $root 'nope.toml') -Environment @{}
Check 'missing file: exit 2' ($r.Code -eq 2)

$empty = Join-Path $root 'empty.toml'
'[dev.apt]' + "`n" + 'packages = ["git"]' | Set-Content -LiteralPath $empty
$r = Invoke-Installer -Arguments '-File', $empty, '-DryRun' -Environment @{ JB_WINGET = '' }
Check 'no winget packages: exit 2, says so' ($r.Code -eq 2 -and $r.Out -match 'no \[GROUP\.winget\] packages')

$r = Invoke-Installer -Arguments '-File', $deps -Environment @{ JB_WINGET = ''; JB_VSWHERE = '' }
Check 'no winget, real run: exit 1, names the fix' ($r.Code -eq 1 -and $r.Out -match 'winget not found')

# Per-architecture entries (#31): vs_requires_<arch> merged on that host
# only, `arch` skips a whole package elsewhere, each skip named in the dry
# run, an unknown name refused.
$perArch = Join-Path $root 'per-arch.toml'
@'
[dev.winget]
packages = ["Microsoft.VisualStudio.BuildTools", "Arm.Only"]

[dev.winget."Microsoft.VisualStudio.BuildTools"]
vs_requires = ["Microsoft.VisualStudio.Workload.VCTools"]
vs_requires_arm64 = ["Microsoft.VisualStudio.Component.VC.Tools.ARM64"]

[dev.winget."Arm.Only"]
arch = ["arm64"]
'@ | Set-Content -LiteralPath $perArch
$noTools = @{ JB_WINGET = ''; JB_VSWHERE = '' }
$r = Invoke-Installer -Arguments '-File', $perArch, '-DryRun' -Environment ($noTools + @{ JRX_HOST_ARCH = 'arm64' })
Check 'per-arch: on arm64, vs_requires_arm64 is added' (
    $r.Code -eq 0 -and $r.Out -match "--add Microsoft\.VisualStudio\.Workload\.VCTools --add $([regex]::Escape($armId)) --includeRecommended")
Check 'per-arch: on arm64, an arch = ["arm64"] package is installed' (
    $r.Out -match 'install --id Arm\.Only ' -and $r.Out -notmatch 'skip')
$r = Invoke-Installer -Arguments '-File', $perArch, '-DryRun' -Environment ($noTools + @{ JRX_HOST_ARCH = 'x64' })
Check 'per-arch: on x64, vs_requires_arm64 is not added' (
    $r.Code -eq 0 -and $r.Out -match '--add Microsoft\.VisualStudio\.Workload\.VCTools --includeRecommended' -and
    $r.Out -notmatch "--add $([regex]::Escape($armId))")
Check 'per-arch: on x64, an arch = ["arm64"] package is not installed' ($r.Out -notmatch 'install --id Arm\.Only')
Check 'per-arch: the dry run names the skipped id, with why' (
    $r.Out -match "skip $([regex]::Escape($armId)) for Microsoft\.VisualStudio\.BuildTools: arm64 only; this host is x64")
Check 'per-arch: the dry run names the skipped package, with why' (
    $r.Out -match 'skip Arm\.Only: arm64 only; this host is x64')
foreach ($bad in @('arch = ["amd64"]', 'vs_requires_amd64 = ["A.B"]')) {
    $f = Join-Path $root 'bad-arch.toml'
    "[dev.winget]`npackages = [`"Microsoft.VisualStudio.BuildTools`"]`n[dev.winget.`"Microsoft.VisualStudio.BuildTools`"]`n$bad" |
        Set-Content -LiteralPath $f
    $r = Invoke-Installer -Arguments '-File', $f, '-DryRun' -Environment ($noTools + @{ JRX_HOST_ARCH = 'x64' })
    Check "per-arch: an unknown architecture is refused ($bad)" (
        $r.Code -eq 1 -and $r.Out -match "unknown architecture 'amd64' \(known: x64, arm64\)")
}

# The Visual Studio probe and modify aim at the table's product (#34): the
# two-instance vswhere above, a winget that lists every id, -Yes and not
# elevated, so the modify is named and skipped rather than run.
$wgLog = Join-Path $root 'winget-ps.log'
$wgStub = Join-Path $root 'winget-stub.ps1'
"Add-Content -LiteralPath '$wgLog' -Value (`$args -join ' ')`nexit 0" | Set-Content -LiteralPath $wgStub
$armToml = Join-Path $root 'arm-bt.toml'
@'
[dev.winget]
packages = ["Microsoft.VisualStudio.BuildTools"]

[dev.winget."Microsoft.VisualStudio.BuildTools"]
vs_requires = ["Microsoft.VisualStudio.Workload.VCTools",
               "Microsoft.VisualStudio.Component.VC.Tools.ARM64"]
'@ | Set-Content -LiteralPath $armToml
$twoVs = @{ JRX_WINGET = $wgStub; JRX_VSWHERE = $vsStub; JRX_WIN_ELEVATED = '0'; T_BT_HAS = '' }
$null = Invoke-Installer -Arguments '-File', (Join-Path $root 'nope.toml') -Environment @{ JRX_WINGET = 'x' }
Check 'Invoke-Installer leaves a variable that was unset, unset' (-not (Test-Path Env:JRX_WINGET))
# Output as one line: an error record is wrapped to the console width, each
# continuation starting with "|".
function Join-Out([string]$Text) { ($Text -replace '\s*\n\s*\|?\s*', ' ') -replace '\s+', ' ' }
if (Test-Path $vsLog) { Remove-Item -LiteralPath $vsLog }
$r = Invoke-Installer -Arguments '-File', $armToml, '-Yes' -Environment $twoVs
$flat = Join-Out $r.Out
Check 'two instances: Enterprise with the component is not "already installed"' (
    $r.Code -eq 1 -and $flat -notmatch 'already installed')
Check 'two instances: the modify targets Build Tools, by product and path' (
    $flat -match 'skipped the modify of Microsoft\.VisualStudio\.Product\.BuildTools at C:\\VS\\BuildTools')
Check 'two instances: vswhere is only ever asked about Build Tools' (
    @(Get-Content -LiteralPath $vsLog | Where-Object { $_ -notmatch "-products $([regex]::Escape($btProduct)) " }).Count -eq 0)
$withArm = $twoVs.Clone(); $withArm.T_BT_HAS = $armId
$r = Invoke-Installer -Arguments '-File', $armToml, '-Yes' -Environment $withArm
Check 'two instances: "already installed" names the Build Tools instance, product and path' (
    $r.Code -eq 0 -and (Join-Out $r.Out) -match
    "Microsoft\.VisualStudio\.BuildTools already installed \(with [^)]*\): $([regex]::Escape($btProduct)) at C:\\VS\\BuildTools")
Check 'install-deps: says where it found winget' ($r.Out -match "winget: found at $([regex]::Escape($wgStub))")
$notVs = Join-Path $root 'not-vs.toml'
"[dev.winget]`npackages = [`"X.Y`"]`n[dev.winget.`"X.Y`"]`nvs_requires = [`"A.B`"]" | Set-Content -LiteralPath $notVs
$r = Invoke-Installer -Arguments '-File', $notVs, '-DryRun' -Environment $noTools
Check 'vs_requires on an id that is no Visual Studio edition: refused, exit 1' (
    $r.Code -eq 1 -and $r.Out -match "X\.Y is not a Visual Studio edition's winget id")

# A stub winget: `list` says "installed" only once `install` has run for that
# id (a marker file per id), and every call is logged. It answers the way the
# real tool does on a FRESH machine, where msstore's source agreement was
# never accepted (just-buildit/just-bashit#312): a list that does not name
# --source winget with --accept-source-agreements fails with
# SOURCE_AGREEMENTS_NOT_ACCEPTED (0x8A150046); an absent id is
# NO_APPLICATIONS_FOUND (0x8A150014), not 1.
$stub = Join-Path $root 'winget.cmd'
$log = Join-Path $root 'winget.log'
@"
@echo off
echo %* >> "$log"
if "%1"=="install" (
    echo. > "$root\inst-%3"
    exit /b 0
)
if not "%1"=="list" exit /b 9
rem Plain `if errorlevel` lines: an `exit /b` reached through `||` hands
rem the caller 0, which would make this stub accept any list.
echo %* | findstr /c:"--source winget" >nul
if errorlevel 1 exit /b -1978335162
echo %* | findstr /c:"--accept-source-agreements" >nul
if errorlevel 1 exit /b -1978335162
if exist "$root\inst-%3" exit /b 0
exit /b -1978335212
"@ | Set-Content -LiteralPath $stub -Encoding ascii

$plain = Join-Path $root 'plain.toml'
'[dev.winget]' + "`n" + 'packages = ["Kitware.CMake", "Git.Git"]' | Set-Content -LiteralPath $plain
$envStub = @{ JB_WINGET = $stub; JB_VSWHERE = '' }
$r = Invoke-Installer -Arguments '-File', $plain -Environment $envStub
# @(...) around the if: an if that yields nothing is $null, not an empty
# array, and strict mode refuses .Count on $null.
$calls = @(if (Test-Path $log) { Get-Content -LiteralPath $log })
Check 'real run: the stub winget was called' ($calls.Count -gt 0)
if ($calls.Count -eq 0) {
    # Without this the reason is lost: show what install-deps said.
    foreach ($v in 'JRX_WINGET', 'JB_WINGET') {
        $set = Test-Path "Env:$v"
        "    | before the run, $v is $(if ($set) { "set to '$([Environment]::GetEnvironmentVariable($v))'" } else { 'unset' })"
    }
    "    | install-deps (exit $($r.Code)) said:"
    $r.Out -split "`r?`n" | ForEach-Object { "    | $_" }
}
Check 'real run, absent ids: exit 0' ($r.Code -eq 0)
Check 'real run: one install per id' (@($calls | Where-Object { $_ -match '^install ' }).Count -eq 2)
Check 'real run: install carries --disable-interactivity' (
    @($calls | Where-Object { $_ -match '^install .*--disable-interactivity' }).Count -eq 2)

Remove-Item -LiteralPath $log
$r = Invoke-Installer -Arguments '-File', $plain -Environment $envStub
$calls = if (Test-Path $log) { @(Get-Content -LiteralPath $log) } else { @() }
Check 're-run: exit 0' ($r.Code -eq 0)
Check 're-run: nothing is installed twice (list probe, not install exit code)' (
    @($calls | Where-Object { $_ -match '^install ' }).Count -eq 0)

# provided_by: another id that provides the same thing is left as it is.
# Git.Git's installer refuses to replace Microsoft.Git, so installing it
# failed on every run.
$other = Join-Path $root 'provided.toml'
"[dev.winget]`npackages = [`"Has.Other`"]`n[dev.winget.`"Has.Other`"]`nprovided_by = [`"No.Such`", `"The.Other`"]" | Set-Content -LiteralPath $other
Remove-Item -LiteralPath $log
Set-Content -LiteralPath (Join-Path $root 'inst-The.Other') -Value ''
$r = Invoke-Installer -Arguments '-File', $other -Environment $envStub
Check 'provided_by: exit 0, names what provides it' ($r.Code -eq 0 -and $r.Out -match 'Has\.Other already provided by The\.Other')
Check 'provided_by: nothing is installed over it' (@(Get-Content -LiteralPath $log | Where-Object { $_ -match '^install ' }).Count -eq 0)
Remove-Item -LiteralPath (Join-Path $root 'inst-The.Other')
$r = Invoke-Installer -Arguments '-File', $other -Environment $envStub
Check 'provided_by: with neither installed, the package itself is' (
    $r.Code -eq 0 -and @(Get-Content -LiteralPath $log | Where-Object { $_ -match '^install --id Has\.Other ' }).Count -eq 1)

# version: one version of a package. $env:STUB_HAVE is the version `list`
# prints for Nats.Server (unset: absent until installed), $env:STUB_RC what
# `install` answers.
$pinStub = Join-Path $root 'winget-pin.cmd'
$pinLog = Join-Path $root 'winget-pin.log'
@"
@echo off
echo %* >> "$pinLog"
rem Labels, not a parenthesized block: an exit /b inside one can hand the
rem caller 0.
if "%1"=="install" goto install
if not "%STUB_HAVE%"=="" goto have
if exist "$root\pinned" exit /b 0
exit /b -1978335212
:have
echo Name                Id           Version   Available  Source
echo Nats.Server thing   Nats.Server  %STUB_HAVE%   9.9   winget
exit /b 0
:install
if "%STUB_RC%"=="0" echo. > "$root\pinned"
exit /b %STUB_RC%
"@ | Set-Content -LiteralPath $pinStub -Encoding ascii
$pin = Join-Path $root 'pin.toml'
function Invoke-Pin {
    # install-deps over a table for Nats.Server whose lines are Body.
    param([string]$Body, [string]$Have = '', [string]$Rc = '0', [switch]$DryRun)
    Remove-Item -LiteralPath $pinLog, "$root\pinned" -ErrorAction SilentlyContinue
    "[dev.winget]`npackages = [`"Nats.Server`"]`n[dev.winget.`"Nats.Server`"]`n$Body" | Set-Content -LiteralPath $pin
    $a = @('-File', $pin) + @(if ($DryRun) { '-DryRun' })
    $r = Invoke-Installer -Arguments $a -Environment @{ JRX_WINGET = $pinStub; JRX_VSWHERE = ''; STUB_HAVE = $Have; STUB_RC = $Rc }
    $calls = @(if (Test-Path $pinLog) { Get-Content -LiteralPath $pinLog })
    # One line: an error record is wrapped to the console's width.
    [pscustomobject]@{
        Code = $r.Code
        Out = ($r.Out -replace '\x1b\[[0-9;]*m' -replace '\s+\|?\s*', ' ')
        Installs = @($calls | Where-Object { $_ -match '^install ' })
    }
}
$v = 'version = "2.10.25"'
$r = Invoke-Pin $v
Check 'version: absent, so that version is installed' (
    $r.Code -eq 0 -and $r.Installs.Count -eq 1 -and $r.Installs[0] -match '^install --id Nats\.Server .*--version 2\.10\.25\s*$')
$r = Invoke-Pin $v -DryRun
Check 'version: the plan shows it' ($r.Code -eq 0 -and $r.Out -match '--version 2\.10\.25')
foreach ($have in '2.10.25', '2.10.25.0') {
    $r = Invoke-Pin $v -Have $have
    Check "version: installed as $have is skipped" (
        $r.Code -eq 0 -and $r.Installs.Count -eq 0 -and $r.Out -match 'Nats\.Server 2\.10\.25 already installed')
}
foreach ($have in '2.12.3', '2.10.250') {
    $r = Invoke-Pin $v -Have $have
    Check "version: installed as $have is named with the wanted one, left alone, exit 0" (
        $r.Code -eq 0 -and $r.Installs.Count -eq 0 -and
        $r.Out -match "Nats\.Server is installed as $([regex]::Escape($have)), not the 2\.10\.25 asked for; left as it is")
}
$r = Invoke-Pin 'version = "9.9.9"' -Rc '-1978335209'
Check 'version: one winget does not have fails, naming package and version' (
    $r.Code -eq 1 -and $r.Out -match 'Nats\.Server: winget has no version 9\.9\.9')
if ($r.Out -notmatch 'has no version') { "    | exit $($r.Code): $($r.Out)" }
foreach ($bad in '"1.0; calc"', '["1.0", "2.0"]', '[]', '""') {
    $r = Invoke-Pin "version = $bad" -DryRun
    Check "version = ${bad}: refused" ($r.Code -eq 1 -and $r.Out -match 'version: not one plain version')
}
foreach ($k in 'vs_requires', 'vs_requires_arm64', 'vs_requires_x64') {
    $r = Invoke-Pin "$v`n$k = [`"A.B`"]" -DryRun
    Check "version with ${k}: refused" ($r.Code -eq 1 -and $r.Out -match 'version: cannot be used with vs_requires')
}
$r = Invoke-Pin "verison = `"1`"`narch = [`"x64`", `"arm64`"]`nprovided_by = [`"No.Such`"]" -DryRun
Check 'an unknown key is named, a known one is not, and the package is still planned' (
    $r.Code -eq 0 -and $r.Out -match 'verison: unknown key, ignored' -and $r.Out -match 'install --id Nats\.Server' -and
    [regex]::Matches($r.Out, 'unknown key').Count -eq 1)
$shKeys = [regex]::Match((Get-Content -Raw (Join-Path $Src 'install-deps.sh')), '(?m)^_WINGET_KEYS=\((.*?)\)').Groups[1].Value
$psKeys = [regex]::Matches(
    [regex]::Match((Get-Content -Raw $Installer), '(?m)^\$WingetKey = @\((.*?)\)').Groups[1].Value,
    "'([^']+)'") | ForEach-Object { $_.Groups[1].Value }
Check 'known winget table keys equal install-deps.sh _WINGET_KEYS' ($shKeys -and ($psKeys -join ' ') -ceq $shKeys)

# An install that "succeeds" but leaves the id unlisted is a failure: the
# probe decides, not the exit code.
$liar = Join-Path $root 'liar.cmd'
"@echo off`r`nif `"%1`"==`"list`" exit /b -1978335212`r`nexit /b 0" | Set-Content -LiteralPath $liar -Encoding ascii
$r = Invoke-Installer -Arguments '-File', $plain -Environment @{ JB_WINGET = $liar; JB_VSWHERE = '' }
Check 'install exits 0 but id still unlisted: exit 1' ($r.Code -eq 1)

# A list that cannot answer (any exit but 0 and NO_APPLICATIONS_FOUND) is an
# error naming its exit code, and nothing is installed over the top: before
# #312 it read as "absent", so an installed uv was upgraded.
$mute = Join-Path $root 'mute.cmd'
$muteLog = Join-Path $root 'mute.log'
"@echo off`r`necho %* >> `"$muteLog`"`r`nif `"%1`"==`"list`" exit /b -1978335162`r`nexit /b 0" |
    Set-Content -LiteralPath $mute -Encoding ascii
$r = Invoke-Installer -Arguments '-File', $plain -Environment @{ JB_WINGET = $mute; JB_VSWHERE = '' }
$calls = @(Get-Content -LiteralPath $muteLog)
Check 'a probe that cannot answer: exit 1, names the exit code' (
    $r.Code -eq 1 -and $r.Out -match 'exit code -1978335162, 0x8A150046')
Check 'a probe that cannot answer: nothing is installed' (
    @($calls | Where-Object { $_ -match '^install ' }).Count -eq 0)

# A vs_requires id is placed on a command line: refuse anything not a plain
# dotted name rather than trying to quote it.
$evil = Join-Path $root 'evil.toml'
@'
[dev.winget]
packages = ["Microsoft.VisualStudio.BuildTools"]
[dev.winget."Microsoft.VisualStudio.BuildTools"]
vs_requires = ["ok.id", "bad id; calc"]
'@ | Set-Content -LiteralPath $evil
$r = Invoke-Installer -Arguments '-File', $evil, '-DryRun' -Environment @{ JB_WINGET = ''; JB_VSWHERE = '' }
Check 'vs_requires with shell metacharacters: refused, exit 1' (
    $r.Code -eq 1 -and $r.Out -match 'not a workload or component id')

# Join-JbCommandLine: each argument reaches a real child process whole. The
# Visual Studio modify step passes --installPath under "Program Files", which
# Start-Process's own array joining split at the space (setup.exe then saw
# "C:\Program" and exited 1).
$echo = Join-Path $root 'echo-args.ps1'
'foreach ($a in $args) { "[$a]" }' | Set-Content -LiteralPath $echo
$cases = @('modify', '--installPath', 'C:\Program Files (x86)\Microsoft Visual Studio\2026\BuildTools',
    'C:\dir with space\', 'say "hi"', 'plain', 'a\\b', 'back\"slash')
$echoed = Join-Path $root 'echoed.txt'
Start-Process -FilePath (Get-Process -Id $PID).Path -Wait -RedirectStandardOutput $echoed `
    -ArgumentList ("-NoProfile -File `"$echo`" " + (Join-JbCommandLine $cases))
Check 'Join-JbCommandLine: a path with spaces, quotes and trailing \ arrive whole' (
    ((Get-Content -LiteralPath $echoed) -join "`n") -eq (($cases | ForEach-Object { "[$_]" }) -join "`n"))
Check 'Join-JbCommandLine: a bare word stays bare' (
    (Join-JbCommandLine 'modify', '--quiet') -eq 'modify --quiet')
# And the modify step uses it: setup.exe gets the joined string, not the array.
Check 'Visual Studio modify passes Join-JbCommandLine to Start-Process' (
    (Get-Content -Raw -LiteralPath $Installer) -match 'ArgumentList = \(Join-JbCommandLine \$setupArgs\)')

Remove-Item -Recurse -Force $root
"`n$pass passed, $fail failed\"
exit $fail
