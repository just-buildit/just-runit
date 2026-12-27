# shellcheck disable=SC2154  # BATS_TEST_TMPDIR, PROJECT_ROOT set by bats/common-setup
# shellcheck disable=SC2016  # PowerShell code in single quotes: $ is for pwsh, not bash
load 'test_helper/common-setup'
_common_setup

# windows-sshd.ps1's text transforms, exercised through Linux pwsh. The rest
# of the script changes a Windows machine and needs one, elevated; these are
# the parts that decide WHAT it writes, and they are pure. Dot-sourcing
# stops at the script's own guard, before anything touches the system.
setup() {
	command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed (setup-system -s pwsh)"
	PS1_FILE="${PROJECT_ROOT}/src/just_runit/windows-sshd.ps1"
	# Under MSYS (the windows runner) pwsh is a Windows program and cannot
	# open /d/a/... paths; hand it the Windows spelling.
	if command -v cygpath >/dev/null 2>&1; then
		PS1_FILE="$(cygpath -w "${PS1_FILE}")"
	fi
}

# Windows' pwsh (the MSYS runner) ends lines CRLF; dropped so a multi-line
# expected output compares the same on every runner. The exit status is
# pwsh's, not the filter's.
_ps() {
	local out rc=0
	out="$(pwsh -NoProfile -Command ". '${PS1_FILE}'; $1" 2>&1)" || rc=$?
	printf '%s\n' "${out//$'\r'/}"
	return "${rc}"
}

@test 'windows-sshd: dot-sourcing defines the functions and changes nothing' {
	run _ps "Get-Command Get-KeyLine, Merge-ManagedBlock, Edit-SshdOption | Measure-Object | % Count"
	assert_success
	assert_output "3"
}

@test 'windows-sshd: only key lines survive, an HTML error page does not' {
	run _ps '(Get-KeyLine "ssh-ed25519 AAAA a`r`n<html>404</html>`n# c`nssh-ed25519 AAAA a`necdsa-sha2-nistp256 BBBB`nsk-ssh-ed25519@openssh.com CCCC") -join "|"'
	assert_success
	assert_output "ssh-ed25519 AAAA a|ecdsa-sha2-nistp256 BBBB|sk-ssh-ed25519@openssh.com CCCC"
}

@test 'windows-sshd: the managed block replaces itself and keeps hand-added keys' {
	run _ps '$a = Merge-ManagedBlock -Existing @("ssh-rsa MINE","") -Body @("k1"); (Merge-ManagedBlock -Existing $a -Body @("k2")) -join "|"'
	assert_success
	assert_output "ssh-rsa MINE||# >>> managed by just-runit windows-sshd.ps1 >>>|k2|# <<< managed by just-runit windows-sshd.ps1 <<<"
}

# A key taken off GitHub must stop working. The rename changed the block's
# markers and left the old block, with its keys, authorized for good.
@test 'windows-sshd: a block written before the rename is replaced, hand-added keys kept' {
	run _ps '(Merge-ManagedBlock -Existing @("ssh-rsa MINE","","# >>> managed by just-bashit windows-sshd.ps1 >>>","ssh-ed25519 GONE","ssh-ed25519 OLD c","# <<< just-bashit <<<","ssh-rsa AFTER") -Body @("k")) -join "|"'
	assert_success
	assert_output "ssh-rsa MINE||ssh-rsa AFTER||# >>> managed by just-runit windows-sshd.ps1 >>>|k|# <<< managed by just-runit windows-sshd.ps1 <<<"
}

@test 'windows-sshd: an old block that lost its end is dropped, a key with a comment or options kept' {
	run _ps '$old = "# >>> managed by just-bashit windows-sshd.ps1 >>>"; $keys = "ssh-ed25519 GONE","ecdsa-sha2-nistp256 GONE2","ssh-ed25519 HAND me@laptop","from=`"10.0.0.1`" ssh-rsa OPT",""
		$want = "ssh-rsa MINE|ssh-ed25519 HAND me@laptop|from=`"10.0.0.1`" ssh-rsa OPT||# >>> managed by just-runit windows-sshd.ps1 >>>|k|# <<< managed by just-runit windows-sshd.ps1 <<<"
		$a = (Merge-ManagedBlock -Existing (@("ssh-rsa MINE", $old) + $keys + @("# >>> managed by just-runit windows-sshd.ps1 >>>","k0","# <<< just-bashit <<<")) -Body @("k")) -join "|"
		$b = (Merge-ManagedBlock -Existing (@("ssh-rsa MINE", $old) + $keys) -Body @("k")) -join "|"
		"before the new block: $($a -ceq $want)"; "at the end of the file: $($b -ceq $want)"; "again: $(((Merge-ManagedBlock -Existing ($a -split "\|") -Body @("k")) -join "|") -ceq $want)"'
	assert_success
	assert_output "before the new block: True
at the end of the file: True
again: True"
}

@test 'windows-sshd: refreshing the block is idempotent' {
	run _ps '$a = Merge-ManagedBlock -Existing @() -Body @("k"); $b = Merge-ManagedBlock -Existing $a -Body @("k"); ($a -join "|") -eq ($b -join "|")'
	assert_success
	assert_output "True"
}

@test 'windows-sshd: the stock commented default is rewritten in place' {
	run _ps '(Edit-SshdOption @("#PasswordAuthentication yes","Subsystem sftp x","Match Group administrators") PasswordAuthentication no) -join "|"'
	assert_success
	assert_output "PasswordAuthentication no|Subsystem sftp x|Match Group administrators"
}

@test 'windows-sshd: a live setting wins over a commented one' {
	run _ps '(Edit-SshdOption @("#PasswordAuthentication yes","PasswordAuthentication yes") PasswordAuthentication no) -join "|"'
	assert_success
	assert_output "#PasswordAuthentication yes|PasswordAuthentication no"
}

@test 'windows-sshd: a missing setting goes ABOVE the first Match, not into it' {
	run _ps '(Edit-SshdOption @("Port 22","Match all","PasswordAuthentication yes") PasswordAuthentication no) -join "|"'
	assert_success
	assert_output "Port 22|PasswordAuthentication no|Match all|PasswordAuthentication yes"
}

@test 'windows-sshd: two live settings are refused, not guessed between' {
	run _ps 'Edit-SshdOption @("PasswordAuthentication yes","PasswordAuthentication no") PasswordAuthentication no'
	assert_failure
	assert_output --partial "refusing to guess"
}

# ---------------------------------------------------------------------------
# The just-runit-sshd-wsl rule and the task that keeps it current (#80). These
# functions change the machine only through cmdlets, so each cmdlet is
# replaced by a stub that records what it was asked to do; a PowerShell
# function shadows a cmdlet of the same name. The adapters are this box's
# real set as Get-NetAdapter -IncludeHidden reported it, trimmed.
# ---------------------------------------------------------------------------
_wsl_stubs() {
	local tmp="${BATS_TEST_TMPDIR}"
	if command -v cygpath >/dev/null 2>&1; then tmp="$(cygpath -w "${tmp}")"; fi
	cat <<-EOF
		\$InformationPreference = 'SilentlyContinue'
		\$env:ProgramData = '${tmp}'
		\$env:SystemRoot = '${tmp}'
		\$global:calls = [System.Collections.Generic.List[string]]::new()
		\$global:rules = @{}
		\$global:remote = @{}
		\$global:tasks = @{}
		\$global:adapters = @(
		    [pscustomobject]@{ Name = 'Wi-Fi'; InterfaceGuid = '{49CABE1F-3F4D-470F-A3BA-55AA87376ACD}' },
		    [pscustomobject]@{ Name = 'vSwitch (WSL (Hyper-V firewall))'; InterfaceGuid = '{368779DA-900F-40BC-88B3-EF8E22D08485}' },
		    [pscustomobject]@{ Name = 'vEthernet (WSL (Hyper-V firewall))'; InterfaceGuid = '{8B2E6D87-C178-428B-985E-0F573BE2496E}' },
		    [pscustomobject]@{ Name = 'vEthernet (Default Switch)'; InterfaceGuid = '{11111111-2222-3333-4444-555555555555}' },
		    [pscustomobject]@{ Name = 'Tailscale'; InterfaceGuid = '{66666666-7777-8888-9999-000000000000}' })
		function Get-NetAdapter { param([switch]\$IncludeHidden) \$global:adapters }
		function Get-NetFirewallRule { param(\$Name) if (\$global:rules.ContainsKey(\$Name)) { [pscustomobject]@{ Name = \$Name } } }
		# A rule's addresses: \$global:remote[name] when a test set one, else Any.
		function Get-NetFirewallAddressFilter { param([Parameter(ValueFromPipeline)]\$Rule)
		    process { [pscustomobject]@{ RemoteAddress = \$(if (\$global:remote.ContainsKey(\$Rule.Name)) { \$global:remote[\$Rule.Name] } else { 'Any' }) } } }
		function Set-NetFirewallRule { param(\$Name, \$Enabled, \$Profile, \$InterfaceAlias, \$RemoteAddress)
		    \$global:calls.Add("set \$Name if=\$(\$InterfaceAlias -join ';') ra=\$(\$RemoteAddress -join ';')") }
		function New-NetFirewallRule { param(\$Name, \$DisplayName, \$Direction, \$Protocol, \$LocalPort, \$Action, \$Profile, \$InterfaceAlias)
		    \$global:rules[\$Name] = \$true; \$global:calls.Add("new \$Name if=\$(\$InterfaceAlias -join ';') port=\$LocalPort") }
		function Remove-NetFirewallRule { param(\$Name) \$global:rules.Remove(\$Name); \$global:calls.Add("remove \$Name") }
		function icacls.exe { \$global:LASTEXITCODE = 0 }
		function New-ScheduledTaskAction { param(\$Execute, \$Argument) [pscustomobject]@{ Execute = \$Execute; Argument = \$Argument } }
		function New-ScheduledTaskTrigger { param([switch]\$AtStartup, [switch]\$AtLogOn, \$User, [switch]\$Once, \$At, \$RepetitionInterval)
		    if (\$AtStartup) { [pscustomobject]@{ Kind = 'startup' } }
		    elseif (\$AtLogOn) { [pscustomobject]@{ Kind = "logon:\$User" } }
		    else { [pscustomobject]@{ Kind = "every:\$(\$RepetitionInterval.TotalMinutes)m" } } }
		function Get-CimClass { param(\$ClassName, \$Namespace) \$ClassName }
		function New-CimInstance { param([switch]\$ClientOnly, \$CimClass) [pscustomobject]@{ Kind = \$CimClass; Subscription = \$null; Enabled = \$false } }
		function New-ScheduledTaskPrincipal { param(\$UserId, \$LogonType, \$RunLevel) [pscustomobject]@{ UserId = \$UserId; LogonType = \$LogonType; RunLevel = \$RunLevel } }
		function New-ScheduledTaskSettingsSet { param([switch]\$AllowStartIfOnBatteries, [switch]\$DontStopIfGoingOnBatteries, [switch]\$StartWhenAvailable, \$ExecutionTimeLimit, \$MultipleInstances)
		    [pscustomobject]@{ Limit = \$ExecutionTimeLimit; Multiple = \$MultipleInstances } }
		function New-TimeSpan { param(\$Minutes) }
		# The real cmdlet refuses an existing name without -Force; so does this.
		function Register-ScheduledTask { param(\$TaskName, \$TaskPath, \$Action, \$Trigger, \$Principal, \$Settings, [switch]\$Force)
		    \$key = "\$TaskPath\$TaskName"
		    if (\$global:tasks.ContainsKey(\$key) -and -not \$Force) { throw "task \$key already exists" }
		    \$global:tasks[\$key] = [pscustomobject]@{ Action = \$Action; Trigger = \$Trigger; Principal = \$Principal; Settings = \$Settings } }
		function Get-ScheduledTask { param(\$TaskPath, \$TaskName)
		    foreach (\$k in @(\$global:tasks.Keys)) {
		        if (\$TaskName) { if (\$k -ne "\$TaskPath\$TaskName") { continue } } elseif (-not \$k.StartsWith(\$TaskPath)) { continue }
		        [pscustomobject]@{ TaskName = \$k; State = \$(if (\$k -in \$global:running) { 'Running' } else { 'Ready' }) } } }
		# A task starts unless a test put it in \$global:dead.
		function Start-ScheduledTask { param(\$TaskPath, \$TaskName) if ("\$TaskPath\$TaskName" -notin \$global:dead) { \$global:running += "\$TaskPath\$TaskName" } }
		function Stop-ScheduledTask { param(\$TaskPath, \$TaskName) \$global:calls.Add("stop \$TaskName running=\$(\$global:running -join ';')") }
		function Unregister-ScheduledTask { param(\$TaskPath, \$TaskName, [switch]\$Confirm) \$global:tasks.Remove("\$TaskPath\$TaskName") }
		function Start-Sleep { param(\$Seconds, \$Milliseconds) }
		function Clear-OldTaskFolder { \$global:calls.Add('folder removed') }
		\$global:running = @(); \$global:dead = @()
		# A machine as releases up to 0.24.1 left it.
		function Set-OldBox {
		    foreach (\$t in 'jb-sshd-key-refresh', 'jb-sshd-wsl-rescope', 'jb-wsl-keepalive') { \$global:tasks["\just-bashit\\\$t"] = 1 }
		    \$global:rules['jb-sshd-wsl'] = \$true
		    New-Item -ItemType Directory -Force (Join-Path \$env:ProgramData 'just-bashit') | Out-Null
		    Set-Content -LiteralPath (Join-Path \$env:ProgramData 'just-bashit/windows-sshd.ps1') -Value 'old' }
		function Set-NewBox { param([string[]]\$Task, [switch]\$Rule)
		    foreach (\$t in \$Task) { \$global:tasks["\just-runit\\\$t"] = 1 }
		    if (\$Rule) { \$global:rules['just-runit-sshd-wsl'] = \$true } }
		function Show-Box {
		    "tasks=\$((\$global:tasks.Keys | Sort-Object) -join ' ')"
		    "rules=\$((\$global:rules.Keys | Sort-Object) -join ' ')"
		    "copy=\$(Test-Path (Join-Path \$env:ProgramData 'just-bashit/windows-sshd.ps1')) dir=\$(Test-Path (Join-Path \$env:ProgramData 'just-bashit'))" }
		Set-Content -LiteralPath (Join-Path \$env:ProgramData 'src.ps1') -Value '# the script'
	EOF
}

_psw() { _ps "$(_wsl_stubs); $1"; }

@test "windows-sshd: the WSL rule is scoped to WSL's vEthernet adapter and nothing else" {
	run _psw 'Sync-WslSshdRule | Out-Null; $global:calls -join "|"'
	assert_success
	assert_output "new just-runit-sshd-wsl if=vEthernet (WSL (Hyper-V firewall)) port=22"
}

@test 'windows-sshd: re-scoping rewrites just-runit-sshd-wsl, never the tailnet port-22 rule' {
	run _psw '$global:rules["just-runit-sshd-wsl"] = $true; $global:rules["OpenSSH-Server-In-TCP"] = $true
		Sync-WslSshdRule | Out-Null; $global:calls -join "|"'
	assert_success
	assert_output "set just-runit-sshd-wsl if=vEthernet (WSL (Hyper-V firewall)) ra="
}

# #219: a re-run that does not name the addresses keeps the rule's own. The
# box this was measured on had a tailnet-only rule, a Public Wi-Fi profile,
# and a re-run that set it to Any.
@test 'windows-sshd: a re-run with no -RemoteAddress keeps a tailnet-only rule' {
	run _psw '$global:rules["OpenSSH-Server-In-TCP"] = $true
		$global:remote["OpenSSH-Server-In-TCP"] = @("100.64.0.0/255.192.0.0", "fd7a:115c:a1e0::/48")
		Sync-SshdPortRule; $global:calls -join "|"'
	assert_success
	assert_line "  kept  firewall: port 22 from 100.64.0.0/255.192.0.0, fd7a:115c:a1e0::/48 (--sshd-allow to change it)"
	assert_line "set OpenSSH-Server-In-TCP if= ra="
}

@test 'windows-sshd: -RemoteAddress narrows the rule' {
	run _psw '$global:rules["OpenSSH-Server-In-TCP"] = $true
		Sync-SshdPortRule -RemoteAddress "100.64.0.0/10", "fd7a:115c:a1e0::/48"; $global:calls -join "|"'
	assert_success
	assert_line "  ok    firewall: port 22 from 100.64.0.0/10, fd7a:115c:a1e0::/48"
	assert_line "set OpenSSH-Server-In-TCP if= ra=100.64.0.0/10;fd7a:115c:a1e0::/48"
}

# $ErrorActionPreference does not reach these cmdlets, so a change Windows
# refused was reported as "ok": port 22 stayed open to every address.
@test 'windows-sshd: every firewall and task change stops the run when refused' {
	run _ps "\$ast = [System.Management.Automation.Language.Parser]::ParseFile('${PS1_FILE}', [ref]\$null, [ref]\$null)"'
		$c = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and
			$n.GetCommandName() -match "^(New|Set|Remove|Enable|Disable)-NetFirewallRule$|^(Register|Set|Unregister)-ScheduledTask$" }, $true))
		"found=$($c.Count -ge 9)"
		$c | Where-Object { $_.Extent.Text -notmatch "-ErrorAction Stop" } | ForEach-Object { "line $($_.Extent.StartLineNumber): $($_.GetCommandName())" }'
	assert_success
	assert_output "found=True"
}

@test 'windows-sshd: widening a narrowed rule takes -RemoteAddress Any, by name' {
	run _psw '$global:rules["OpenSSH-Server-In-TCP"] = $true
		$global:remote["OpenSSH-Server-In-TCP"] = @("100.64.0.0/255.192.0.0")
		Sync-SshdPortRule -RemoteAddress Any; $global:calls -join "|"'
	assert_success
	assert_line "  ok    firewall: port 22 from Any"
	assert_line "set OpenSSH-Server-In-TCP if= ra=Any"
}

@test 'windows-sshd: a missing rule is created, admitting any address' {
	run _psw 'Sync-SshdPortRule; $global:calls -join "|"'
	assert_success
	assert_line "  kept  firewall: port 22 from Any (--sshd-allow to change it)"
	assert_line "new OpenSSH-Server-In-TCP if= port=22|set OpenSSH-Server-In-TCP if= ra="
}

# Read from the parse tree: the param has no default, so an omitted
# --sshd-allow reaches Sync-SshdPortRule as nothing, not as Any.
@test 'windows-sshd: -RemoteAddress has no default, and the main body passes it through' {
	run _ps "\$ast = [System.Management.Automation.Language.Parser]::ParseFile('${PS1_FILE}', [ref]\$null, [ref]\$null)"'
		$p = $ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq "RemoteAddress" }
		"default=[$($p.DefaultValue)]"
		$calls = @($ast.EndBlock.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq "Sync-SshdPortRule" }, $true))
		"calls=$($calls.Count) $($calls[0].Extent.Text)"
		$raw = @($ast.EndBlock.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq "Set-NetFirewallRule" -and $n.Extent.Text -match "OpenSSH" }, $true))
		"raw=$($raw.Count)"'
	assert_success
	assert_line "default=[]"
	assert_line 'calls=1 Sync-SshdPortRule -RemoteAddress $RemoteAddress'
	assert_line "raw=0"
}

@test 'windows-sshd: with no WSL adapter the rule is left alone' {
	run _psw '$global:adapters = @($global:adapters | ? Name -notlike "vEthernet (WSL*")
		"$(Sync-WslSshdRule) calls=$($global:calls.Count)"'
	assert_success
	assert_output "False calls=0"
}

@test 'windows-sshd: the re-scope task is registered once, and a re-run replaces it' {
	run _psw 'Register-WslRescopeTask -Source (Join-Path $env:ProgramData "src.ps1")
		Register-WslRescopeTask -Source (Join-Path $env:ProgramData "src.ps1")
		$t = $global:tasks["\just-runit\sshd-wsl-rescope"]
		"tasks=$($global:tasks.Count)"
		"user=$($t.Principal.UserId) level=$($t.Principal.RunLevel)"
		"args=$($t.Action.Argument)"
		"triggers=$(($t.Trigger | % { $_.Kind }) -join ",")"
		"event=$(@($t.Trigger)[1].Subscription)"
		"copied=$(Test-Path (Join-Path $env:ProgramData "just-runit/windows-sshd.ps1"))"'
	assert_success
	assert_line "tasks=1"
	assert_line "user=S-1-5-18 level=Highest"
	assert_line --regexp '^args=.*-File ".*just-runit.windows-sshd\.ps1" -RescopeWslRule$'
	assert_line "triggers=startup,MSFT_TaskEventTrigger"
	assert_line --partial "Provider[@Name='Microsoft-Windows-Hyper-V-VmSwitch'] and EventID=9"
	assert_line "copied=True"
}

@test 'windows-sshd: the scope check tells a current rule from a stale one' {
	run _psw '$a = $global:adapters
		"current=$((Test-WslRuleScope "v2.33|IF={8b2e6d87-c178-428b-985e-0f573be2496e}|Name=x|" $a).Current)"
		"stale=$((Test-WslRuleScope "v2.33|IF={82ff2c64-3728-4917-9137-caa0c2c7a04b}|" $a).Current)"
		"vswitch=$((Test-WslRuleScope "v2.33|IF={368779DA-900F-40BC-88B3-EF8E22D08485}|" $a).Current)"
		"noadapter=$((Test-WslRuleScope "v2.33|IF={8B2E6D87-C178-428B-985E-0F573BE2496E}|" @()).Current)"
		"norule=$((Test-WslRuleScope $null $a).Current)"'
	assert_success
	assert_output "current=True
stale=False
vswitch=False
noadapter=False
norule=False"
}

@test 'windows-sshd: the WSL rule is scoped in one place, which setup and the task both call' {
	# Every firewall cmdlet given -InterfaceAlias must sit inside
	# Sync-WslSshdRule; a second copy is the one that drifts.
	ast_q='$ast = [System.Management.Automation.Language.Parser]::ParseFile("'"${PS1_FILE}"'", [ref]$null, [ref]$null)
		$scoped = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and
		    $n.GetCommandName() -match "^(Set|New)-NetFirewallRule$" -and
		    @($n.CommandElements | ? { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -eq "InterfaceAlias" }).Count }, $true))
		$outside = @($scoped | ? { $p = $_.Parent; while ($p -and -not ($p -is [System.Management.Automation.Language.FunctionDefinitionAst])) { $p = $p.Parent }; -not $p -or $p.Name -ne "Sync-WslSshdRule" })
		$callers = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq "Sync-WslSshdRule" }, $true)).Count
		"scoped=$($scoped.Count) outside=$($outside.Count) callers=$callers"'
	run pwsh -NoProfile -Command "${ast_q}"
	assert_success
	assert_output "scoped=2 outside=0 callers=2"
}

# ---------------------------------------------------------------------------
# A pending servicing reboot (#166). Add-WindowsCapability fails with a raw
# 0x800f0950 while CBS waits on a reboot; the script refuses first, and
# only when the capability actually needs installing. Test-Path answers
# from $global:present for the registry, so a test names the keys present.
# ---------------------------------------------------------------------------
_cap_stubs() {
	cat <<-'EOF2'
		$InformationPreference = 'SilentlyContinue'
		$global:adds = 0
		$global:present = @()
		$global:capState = 'NotPresent'
		$cbs = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing'
		function Get-WindowsCapability { param([switch]$Online, $Name)
		    [pscustomobject]@{ Name = 'OpenSSH.Server~~~~0.0.1.0'; State = $global:capState } }
		function Add-WindowsCapability { param([switch]$Online, $Name) $global:adds++ }
		function Test-Path { param($LiteralPath) $global:present -contains $LiteralPath }
		function Try-Install { try { Install-SshdCapability; 'proceeded' } catch { "refused: $_" }; "adds=$($global:adds)" }
	EOF2
}

_psc() { _ps "$(_cap_stubs); $1"; }

@test 'windows-sshd: a pending reboot with sshd missing refuses and installs nothing' {
	run _psc '$global:present = @("$cbs\RebootPending"); Try-Install'
	assert_success
	assert_line --regexp '^refused: reboot pending: .*\(RebootPending\).*Reboot Windows, then re-run setup-system -s sshd\.$'
	assert_line "adds=0"
}

@test 'windows-sshd: a pending reboot does not block an installed sshd' {
	run _psc '$global:present = @("$cbs\RebootPending", "$cbs\RebootInProgress")
		$global:capState = "Installed"; Try-Install
		$global:capState = "InstallPending"; Try-Install'
	assert_success
	assert_output "proceeded
adds=0
proceeded
adds=0"
}

@test 'windows-sshd: with no reboot pending a missing sshd is installed' {
	run _psc 'Try-Install'
	assert_success
	assert_output "proceeded
adds=1"
}

@test "windows-sshd: Windows Update's flag and pending renames alone do not refuse" {
	run _psc '$global:present = @(
		    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired",
		    "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager")
		Try-Install'
	assert_success
	assert_output "proceeded
adds=1"
}

# ---------------------------------------------------------------------------
# The PowerShell MSI's architecture (#171). An x64 process emulated on ARM64
# Windows -- one started from x64 Git Bash -- sees AMD64 in every
# environment variable; the registry value is the machine's. Get-ItemProperty
# is stubbed: a function shadows the cmdlet, and Linux pwsh has no HKLM:.
# ---------------------------------------------------------------------------
_arch_stub() {
	# $1: what the registry holds, or empty for a read that fails.
	if [[ -n $1 ]]; then
		printf 'function Get-ItemProperty { param($LiteralPath, $Name, $ErrorAction) if ($LiteralPath -ne $MachineArchKey -or $Name -ne "PROCESSOR_ARCHITECTURE") { throw "wrong key" }; [pscustomobject]@{ PROCESSOR_ARCHITECTURE = "%s" } }' "$1"
	else
		printf 'function Get-ItemProperty { param($LiteralPath, $Name, $ErrorAction) throw "no such key" }'
	fi
}

@test 'windows-sshd: an emulated x64 process on ARM64 still picks the arm64 MSI' {
	run _ps "$(_arch_stub ARM64); \$env:PROCESSOR_ARCHITECTURE = 'AMD64'; \$env:PROCESSOR_ARCHITEW6432 = ''; Get-MachineArch"
	assert_success
	assert_output "arm64"
}

@test 'windows-sshd: the registry names x64 on an x64 machine' {
	run _ps "$(_arch_stub AMD64); \$env:PROCESSOR_ARCHITECTURE = 'AMD64'; Get-MachineArch"
	assert_success
	assert_output "x64"
}

@test 'windows-sshd: a failed registry read falls back to the environment' {
	run _ps "$(_arch_stub ''); \$env:PROCESSOR_ARCHITECTURE = 'x86'; \$env:PROCESSOR_ARCHITEW6432 = 'ARM64'; Get-MachineArch"
	assert_success
	assert_output "arm64"
}

@test 'windows-sshd: an architecture with no MSI is refused, by name' {
	run _ps "$(_arch_stub IA64); Get-MachineArch"
	assert_failure
	assert_output --partial "no PowerShell MSI for architecture IA64"
}

@test 'windows-sshd: the MSI pick goes through Get-MachineArch' {
	run grep -c 'arch = Get-MachineArch' "${PROJECT_ROOT}/src/just_runit/windows-sshd.ps1"
	assert_output "1"
	run grep -n 'env:PROCESSOR_ARCHITE' "${PROJECT_ROOT}/src/just_runit/windows-sshd.ps1"
	assert_output --regexp '^[0-9]+:    if \(-not \$machine\) \{ \$machine = \$env:PROCESSOR_ARCHITEW6432 \}
[0-9]+:    if \(-not \$machine\) \{ \$machine = \$env:PROCESSOR_ARCHITECTURE \}$'
}

# ---------------------------------------------------------------------------
# The ssh-agent service (#190): Disabled as Windows ships it, Automatic and
# running after. Get-Service answers from $global:svc ($null: the client
# capability is absent); Set-Service and Start-Service record their calls.
# ---------------------------------------------------------------------------
_agent_stubs() {
	cat <<-'EOF2'
		$global:calls = @()
		$global:svc = [pscustomobject]@{ StartType = 'Disabled'; Status = 'Stopped' }
		function Get-Service { param($Name, $ErrorAction) if ($Name -ne 'ssh-agent') { throw "wrong service $Name" }; $global:svc }
		function Set-Service { param($Name, $StartupType) $global:calls += "set $Name $StartupType" }
		function Start-Service { param($Name) $global:calls += "start $Name" }
	EOF2
}

@test 'windows-sshd: -SshAgent sets a Disabled agent to Automatic and starts it' {
	run _ps "$(_agent_stubs); Enable-SshAgentService; \$global:calls -join '|'"
	assert_success
	assert_output --partial "ssh-agent running, starts at boot"
	assert_line "set ssh-agent Automatic|start ssh-agent"
}

@test 'windows-sshd: an agent already Automatic and running is left alone' {
	run _ps "$(_agent_stubs); \$global:svc = [pscustomobject]@{ StartType = 'Automatic'; Status = 'Running' }; Enable-SshAgentService; 'calls=' + (\$global:calls -join '|')"
	assert_success
	assert_line "calls="
}

@test 'windows-sshd: no ssh-agent service is a note, not a failure' {
	run _ps "$(_agent_stubs); \$global:svc = \$null; Enable-SshAgentService; 'calls=' + (\$global:calls -join '|')"
	assert_success
	assert_output --partial "no ssh-agent service"
	assert_line "calls="
}

# The main body is not run here (it needs an elevated Windows), so its
# wiring is read from the parse tree: -SshAgent, and only -SshAgent, calls
# Enable-SshAgentService.
@test 'windows-sshd: the main body enables the agent under -SshAgent' {
	run _ps "\$ast = [System.Management.Automation.Language.Parser]::ParseFile('${PS1_FILE}', [ref]\$null, [ref]\$null)"'
		$ifs = $ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.IfStatementAst] -and $_.Clauses[0].Item2.Extent.Text -match "Enable-SshAgentService" }
		($ifs | ForEach-Object { $_.Clauses[0].Item1.Extent.Text }) -join "|"'
	assert_success
	assert_output '$SshAgent'
}

# ---------------------------------------------------------------------------
# The key-refresh task (#215): the GitHub key list re-mirrored at startup and
# every few hours, so a machine registered later is let in with no visit. A
# fetch that fails or is empty must leave the file alone -- written, it would
# lock every machine out of a key-only box.
# ---------------------------------------------------------------------------
_refresh_stubs() {
	cat <<-'EOF2'
		$global:writes = @()
		function Write-AuthorizedKey { param($User, $Keys) $global:writes += "$User<-$($Keys -join ';')"; 'C:\keys' }
	EOF2
}

@test 'windows-sshd: a failed key fetch leaves the key file untouched' {
	run _ps "$(_refresh_stubs)"'
		function Invoke-RestMethod { throw "no route to github.com" }
		Invoke-KeyRefresh -GitHubUser u -User matt; "writes=$($global:writes.Count)"'
	assert_success
	assert_line --partial "unchanged: fetch failed (no route to github.com)"
	assert_line "writes=0"
}

@test 'windows-sshd: an empty or HTML key list leaves the key file untouched' {
	run _ps "$(_refresh_stubs)"'
		function Invoke-RestMethod { "<html>rate limited</html>" }
		Invoke-KeyRefresh -GitHubUser u -User matt; "writes=$($global:writes.Count)"'
	assert_success
	assert_line "unchanged: no keys at https://github.com/u.keys"
	assert_line "writes=0"
}

@test 'windows-sshd: a good key list is written for the user' {
	run _ps "$(_refresh_stubs)"'
		function Invoke-RestMethod { "ssh-ed25519 AAAAa`nssh-ed25519 AAAAb`n" }
		Invoke-KeyRefresh -GitHubUser u -User matt; $global:writes -join "|"'
	assert_success
	assert_line "refreshed: 2 key(s) from https://github.com/u.keys into C:\keys"
	assert_line "matt<-ssh-ed25519 AAAAa;ssh-ed25519 AAAAb"
}

@test 'windows-sshd: the key-refresh task runs the protected copy as SYSTEM, at startup and every 4 h' {
	run _psw 'Register-KeyRefreshTask -Source (Join-Path $env:ProgramData "src.ps1") -GitHubUser u -User matt
		Register-KeyRefreshTask -Source (Join-Path $env:ProgramData "src.ps1") -GitHubUser u -User matt
		$t = $global:tasks["\just-runit\sshd-key-refresh"]
		"tasks=$($global:tasks.Count)"
		"user=$($t.Principal.UserId) level=$($t.Principal.RunLevel)"
		"args=$($t.Action.Argument)"
		"triggers=$(($t.Trigger | % { $_.Kind }) -join ",")"
		"multiple=$($t.Settings.Multiple)"'
	assert_success
	assert_line "tasks=1"
	assert_line "user=S-1-5-18 level=Highest"
	assert_line --regexp '^args=.*-File ".*just-runit.windows-sshd\.ps1" -RefreshKeys -GitHubUser u -User matt$'
	assert_line "triggers=startup,every:240m"
	assert_line "multiple=IgnoreNew"
}

# ---------------------------------------------------------------------------
# The WSL keep-alive: one wsl.exe client, as the user, from boot.
# ---------------------------------------------------------------------------
@test 'windows-sshd: the keep-alive runs as the user with no logon, forever, one at a time' {
	run _psw '$env:COMPUTERNAME = "BOX"
		Register-WslKeepAliveTask -User matt
		Register-WslKeepAliveTask -User matt
		$t = $global:tasks["\just-runit\wsl-keepalive"]
		"tasks=$($global:tasks.Count)"
		"user=$($t.Principal.UserId) logon=$($t.Principal.LogonType) level=$($t.Principal.RunLevel)"
		"exe=$(Split-Path -Leaf $t.Action.Execute) args=$($t.Action.Argument)"
		"triggers=$(($t.Trigger | % { $_.Kind }) -join ",")"
		"limit=$($t.Settings.Limit) multiple=$($t.Settings.Multiple)"'
	assert_success
	assert_line "tasks=1"
	assert_line "user=BOX\matt logon=S4U level=Limited"
	assert_line "exe=wsl.exe args=--exec /bin/sleep infinity"
	assert_line "triggers=startup,logon:BOX\matt,every:5m"
	assert_line "limit=00:00:00 multiple=IgnoreNew"
}

@test 'windows-sshd: a distro list in UTF-16 is read as distros; none is no keep-alive' {
	tmp="${BATS_TEST_TMPDIR}"
	run _ps "\$env:SystemRoot = '${tmp}'; New-Item -ItemType Directory -Force (Join-Path '${tmp}' System32) | Out-Null
		New-Item -ItemType File -Force (Join-Path '${tmp}' System32/wsl.exe) | Out-Null"'
		function wsl.exe { $global:LASTEXITCODE = 0; $global:out }
		Set-Alias -Name (Join-Path $env:SystemRoot "System32/wsl.exe") -Value wsl.exe
		$global:out = @("U`0b`0u`0n`0t`0u`0", "")
		"one=$(Test-WslDistro)"
		$global:out = @("", " ")
		"none=$(Test-WslDistro)"'
	assert_success
	assert_line "one=True"
	assert_line "none=False"
}

# The main body's wiring, read from the parse tree as above: the refresh task
# only with a GitHub source (a -KeysFile has nothing to re-read), the
# keep-alive only when the user has a distro.
@test 'windows-sshd: the main body registers each task under its own condition' {
	run _ps "\$ast = [System.Management.Automation.Language.Parser]::ParseFile('${PS1_FILE}', [ref]\$null, [ref]\$null)"'
		$ifs = $ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.IfStatementAst] }
		foreach ($n in "Register-KeyRefreshTask", "Register-WslKeepAliveTask") {
		    $hit = @($ifs | Where-Object { $_.Clauses[0].Item2.Extent.Text -match $n })
		    "$n when $($hit[0].Clauses[0].Item1.Extent.Text) count=$($hit.Count)" }'
	assert_success
	assert_line 'Register-KeyRefreshTask when $GitHubUser count=1'
	assert_line 'Register-WslKeepAliveTask when Test-WslDistro count=1'
}

# ---------------------------------------------------------------------------
# The names from before the rename. A machine is reached through these, so an
# old one goes only when its replacement is there.
# ---------------------------------------------------------------------------
@test 'windows-sshd: with every replacement in place, nothing with an old name is left' {
	run _psw 'Set-OldBox; Set-NewBox sshd-key-refresh, sshd-wsl-rescope, wsl-keepalive -Rule
		Clear-OldTask; Show-Box; $global:calls -join "|"'
	assert_success
	assert_line 'tasks=\just-runit\sshd-key-refresh \just-runit\sshd-wsl-rescope \just-runit\wsl-keepalive'
	assert_line 'rules=just-runit-sshd-wsl'
	assert_line 'copy=False dir=False'
	assert_line --regexp 'stop jb-wsl-keepalive running=.just-runit.wsl-keepalive\|'
	assert_line --partial 'folder removed'
}

@test 'windows-sshd: an old task this run did not replace stays, with the script it runs' {
	run _psw 'Set-OldBox; Set-NewBox sshd-wsl-rescope, wsl-keepalive -Rule
		Clear-OldTask; Show-Box; $global:calls -join "|"'
	assert_success
	assert_line 'tasks=\just-bashit\jb-sshd-key-refresh \just-runit\sshd-wsl-rescope \just-runit\wsl-keepalive'
	assert_line 'copy=True dir=True'
	refute_output --partial 'folder removed'
}

@test 'windows-sshd: the old keep-alive stays when the new one does not run' {
	run _psw 'Set-OldBox; Set-NewBox sshd-key-refresh, sshd-wsl-rescope, wsl-keepalive -Rule
		$global:dead = @("\just-runit\wsl-keepalive"); Clear-OldTask; Show-Box; $global:calls -join "|"'
	assert_success
	assert_line --partial 'tasks=\just-bashit\jb-wsl-keepalive '
	refute_output --partial 'stop jb-wsl-keepalive'
}

@test 'windows-sshd: the old WSL rule stays until the new one exists, then goes' {
	run _psw 'Set-OldBox; Set-NewBox sshd-key-refresh, sshd-wsl-rescope, wsl-keepalive
		Clear-OldTask; Show-Box
		Sync-WslSshdRule | Out-Null; Show-Box; $global:calls -join "|"'
	assert_success
	assert_line 'rules=jb-sshd-wsl'
	assert_line 'rules=just-runit-sshd-wsl'
	assert_line --regexp 'new just-runit-sshd-wsl .*\|remove jb-sshd-wsl$'
}

@test 'windows-sshd: a file someone else put in the old folder keeps the folder' {
	run _psw 'Set-OldBox; Set-NewBox sshd-key-refresh, sshd-wsl-rescope, wsl-keepalive -Rule
		Set-Content (Join-Path $env:ProgramData "just-bashit/mine.txt") x; Clear-OldTask; Show-Box'
	assert_success
	assert_line 'copy=False dir=True'
}

@test 'windows-sshd: the main body clears the old names once, after sshd is listening' {
	run _ps "\$ast = [System.Management.Automation.Language.Parser]::ParseFile('${PS1_FILE}', [ref]\$null, [ref]\$null)"'
		$t = $ast.EndBlock.Statements | % { $_.Extent.Text }
		$c = @(0..($t.Count-1) | ? { $t[$_] -eq "Clear-OldTask" }); $l = @(0..($t.Count-1) | ? { $t[$_] -like "if (-not `$listening)*" })
		"calls=$($c.Count) after=$($c[0] -gt $l[0])"'
	assert_success
	assert_output 'calls=1 after=True'
}
