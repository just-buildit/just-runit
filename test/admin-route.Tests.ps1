# Behaviour tests for the admin route in pkg.ps1 (#29): Get-JbAdminChannel,
# Get-JbAdminRoute and Wait-JbLoggedProcess, which setup-system.ps1's sshd
# step uses to elevate without a UAC prompt once a machine's sshd is set up.
#
#   pwsh -NoProfile -File test/admin-route.Tests.ps1
#
# No real ssh: a stub client (a .ps1 here) prints what the far end would.
# JRX_WIN_ELEVATED pins "is this shell elevated?", so the result does not
# depend on the runner's own token. PowerShell 7 (pkg.ps1 requires it), on
# Windows and Linux alike.
#
# Exit status is the number of failed checks.
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path (Split-Path -Parent $PSScriptRoot) 'src\just_runit\pkg.ps1')
$pass = 0; $fail = 0
function Check($name, $cond) {
    if ($cond) { $script:pass++; "  ok    $name" } else { $script:fail++; "  FAIL  $name" }
}
"edition: $($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion)"

$tmp = Join-Path ([IO.Path]::GetTempPath()) "jrx-route-$PID"
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$env:USERNAME = 'someone'; $env:COMPUTERNAME = 'THISBOX'
Remove-Item Env:JRX_WIN_HOST -ErrorAction SilentlyContinue

function Build-Stub {
    # A stand-in ssh client: records its arguments, prints $Lines, exits
    # $Code.
    param([string]$Name, [string[]]$Lines, [int]$Code = 0)
    $p = Join-Path $tmp "$Name.ps1"
    $quoted = ($Lines | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ', '
    @"
`$args -join ' ' | Set-Content -LiteralPath '$tmp\$Name.args'
@($quoted) | ForEach-Object { `$_ }
exit $Code
"@ | Set-Content -LiteralPath $p
    $p
}

# --- Get-JbAdminChannel -----------------------------------------------------
"channel"
$ok = Build-Stub 'ok' @('THISBOX', 'True')
Check 'channel: this machine, elevated -> user@127.0.0.1' (
    (Get-JbAdminChannel -Ssh $ok) -eq 'someone@127.0.0.1')
$a = Get-Content -LiteralPath "$tmp\ok.args" -Raw
Check 'channel: BatchMode, so a refused key never asks for a password' ($a -match 'BatchMode=yes')
Check 'channel: the probe asks for COMPUTERNAME and the elevation check' (
    $a -match 'COMPUTERNAME' -and $a -match 'IsInRole')
Check 'channel: the probe is one line (it goes onto a command line)' (
    $a.TrimEnd() -notmatch "[\r\n]")
Check 'channel: another machine answering is not this one' (
    -not (Get-JbAdminChannel -Ssh (Build-Stub 'other' @('OTHERBOX', 'True'))))
Check 'channel: this machine, not elevated -> no channel' (
    -not (Get-JbAdminChannel -Ssh (Build-Stub 'lowtok' @('THISBOX', 'False'))))
Check 'channel: a failed connection -> no channel' (
    -not (Get-JbAdminChannel -Ssh (Build-Stub 'refused' @('THISBOX', 'True') 255)))
Check 'channel: extra output is not an answer' (
    -not (Get-JbAdminChannel -Ssh (Build-Stub 'noisy' @('THISBOX', 'True', 'more'))))
$slow = Join-Path $tmp 'slow.ps1'
"Start-Sleep -Seconds 30; 'THISBOX'; 'True'" | Set-Content -LiteralPath $slow
$sw = [Diagnostics.Stopwatch]::StartNew()
$c = Get-JbAdminChannel -Ssh $slow -TimeoutMs 1500
Check 'channel: a far end that never answers -> no channel, within the bound' (
    -not $c -and $sw.Elapsed.TotalSeconds -lt 15)
Check 'channel: a client that cannot run -> no channel, no error' (
    -not (Get-JbAdminChannel -Ssh (Join-Path $tmp 'missing.exe')))
$env:JRX_WIN_HOST = 'gateway'
Check 'channel: JRX_WIN_HOST names the host' ((Get-JbAdminChannel -Ssh $ok) -eq 'someone@gateway')
Remove-Item Env:JRX_WIN_HOST
$key = Join-Path $tmp 'thisbox'; Set-Content -LiteralPath $key -Value 'k'
$null = Get-JbAdminChannel -Ssh $ok -KeyPath $key
Check 'channel: an existing key is offered with -i' (
    (Get-Content -LiteralPath "$tmp\ok.args" -Raw) -match [regex]::Escape("-i $key"))

# --- ConvertTo-JbArgument / Start-JbProcess: each argument arrives whole --
"quoting"
$echo = Join-Path $tmp 'echo.ps1'
'$args | ForEach-Object { "<$_>" }' | Set-Content -LiteralPath $echo
$tricky = @('plain', 'two words', 'a"quote', 'trail\', 'back\"slash', '', '$env:X; & { 1 }')
$p = Start-JbProcess -FilePath $echo -ArgumentList $tricky -StdOut "$tmp\echo.out" -StdErr "$tmp\echo.err"
$p.WaitForExit()
$back = @(Get-Content -LiteralPath "$tmp\echo.out")
Check 'quoting: every argument arrives whole and unchanged' (
    ($back -join '|') -eq (($tricky | ForEach-Object { "<$_>" }) -join '|'))

# --- Get-JbAdminRoute: first match wins ------------------------------------
"route"
$none = Build-Stub 'none' @() 255
$env:JRX_WIN_ELEVATED = '1'
Remove-Item -LiteralPath "$tmp\ok.args"
Check 'route: elevated first, the channel is not even tried' (
    (Get-JbAdminRoute -Ssh $ok).Route -eq 'elevated' -and -not (Test-Path "$tmp\ok.args"))
$env:JRX_WIN_ELEVATED = '0'
$r = Get-JbAdminRoute -Ssh $ok -AssumeYes
Check 'route: then the ssh channel, even under -AssumeYes' ($r.Route -eq 'ssh' -and $r.Dest -eq 'someone@127.0.0.1')
Check 'route: no channel and -AssumeYes -> skip, never a prompt' (
    (Get-JbAdminRoute -Ssh $none -AssumeYes).Route -eq 'skip')
Check 'route: no channel -> one UAC prompt' ((Get-JbAdminRoute -Ssh $none).Route -eq 'uac')
Check 'route: no ssh client at all -> UAC' ((Get-JbAdminRoute -Ssh '').Route -eq 'uac')
Remove-Item Env:JRX_WIN_ELEVATED

# --- Wait-JbLoggedProcess: the log is relayed WHILE the process runs -------
"relay"
$log = Join-Path $tmp 'relay.txt'
$writer = Join-Path $tmp 'writer.ps1'
@"
Add-Content -LiteralPath '$log' -Value 'first' -Encoding UTF8
Start-Sleep -Milliseconds 1500
Add-Content -LiteralPath '$log' -Value 'second' -Encoding UTF8
exit 3
"@ | Set-Content -LiteralPath $writer
$exe = (Get-Process -Id $PID).Path
$p = Start-Process $exe -PassThru -NoNewWindow -ArgumentList '-NoProfile', '-File', "`"$writer`""
$got = [Collections.Generic.List[object]]::new()
$rc = Wait-JbLoggedProcess -Process $p -Log $log -PollMs 100 -OnLine {
    param($l) $got.Add([pscustomobject]@{ Line = $l; Running = -not $p.HasExited })
}
Check 'relay: every line, in order, no BOM' (($got.Line -join ',') -eq 'first,second')
Check 'relay: the first line arrived while the process still ran' (
    $got.Count -ge 1 -and $got[0].Running)
Check 'relay: returns the process exit code' ($rc -eq 3)
$p2 = Start-Process $exe -PassThru -NoNewWindow -ArgumentList '-NoProfile', '-Command', 'exit 0'
Check 'relay: no log written -> no lines, exit code still returned' (
    (Wait-JbLoggedProcess -Process $p2 -Log (Join-Path $tmp 'never.txt') -PollMs 100 -OnLine { throw 'no' }) -eq 0)

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
"admin-route: $pass passed, $fail failed"
exit $fail
