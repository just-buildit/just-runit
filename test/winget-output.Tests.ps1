# Behaviour tests for winget's output relay in pkg.ps1: Test-JbProgressFrame
# and Invoke-JbWinget. winget redraws its spinner and progress bar with a
# bare CR, and PowerShell ends a native program's line at a bare CR, so each
# redraw printed as its own line.
#
#   pwsh -NoProfile -File test/winget-output.Tests.ps1
#
# The stand-in winget is a child pwsh writing the same bytes to stdout: a
# real native process, so the CR splitting is PowerShell's own. PowerShell 7
# (pkg.ps1 requires it), on Windows and Linux alike.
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

"frames"
# The bar's block characters by code point, so this file stays ASCII: full
# block, medium shade, and the full block as a code-page-437 console decodes
# winget's UTF-8 for it.
$full = [string][char]0x2588; $shade = [string][char]0x2592
$cp437 = [string][char]0x0393 + [char]0x00FB + [char]0x00EA
foreach ($f in '', '   ', '  - ', '  \ ', '  | ', '  / ', "  $($full * 6)$($shade * 4)  1.20 MB / 5.00 MB",
    "  $($cp437 * 2)$shade  1024 KB / 3 MB", "  $($shade * 6)  40%", '100%') {
    Check "a redraw is a frame: '$f'" (Test-JbProgressFrame $f)
}
foreach ($l in 'Found Git [Git.Git] Version 2.47.1', 'Successfully installed',
    'Downloading https://example.invalid/x.exe', 'Starting package install...',
    '  - Microsoft.VisualStudio.Component.VC.Tools.ARM64', 'No package found matching input criteria.') {
    Check "a real line is kept: '$l'" (-not (Test-JbProgressFrame $l))
}

"relay"
$exe = (Get-Process -Id $PID).Path
$bytes = '[Console]::Out.Write("Found Git [Git.Git]`n  - `r  \ `r  | `r  ' + ($full * 4) + ($shade * 2) +
    '  1.00 MB / 2.00 MB`r  ' + ($full * 6) + '  2.00 MB / 2.00 MB`r`nSuccessfully installed`n"); exit 3'
$raw = @(& $exe -NoProfile -Command $bytes)
Check 'the stand-in really splits into one line per redraw' ($raw.Count -ge 6)
$shown = Invoke-JbWinget -Winget $exe -Arguments @('-NoProfile', '-Command', $bytes) 6>&1 *>&1 |
    ForEach-Object { "$_" }
$rc = $LASTEXITCODE
$shown = @($shown | Where-Object { $_ })
Check 'only the real lines reach the host' (($shown -join '|') -eq 'Found Git [Git.Git]|Successfully installed')
Check "winget's exit code is kept in LASTEXITCODE" ($rc -eq 3)

"call sites"
$src = Join-Path (Split-Path -Parent $PSScriptRoot) 'src\just_runit'
$direct = @(Get-ChildItem -LiteralPath $src -Filter *.ps1 | Select-String -Pattern '\$winget\b[^#]*\|\s*Out-Host' -CaseSensitive:$false)
Check 'no winget call relays its output around Invoke-JbWinget' ($direct.Count -eq 0)
$child = (Get-Content -LiteralPath (Join-Path $src 'setup-system.ps1') -Raw) -split '(?m)^function ' |
    Where-Object { $_ -like 'Invoke-Child*' }
Check "Invoke-Child drops a child's redraws" ($child -match 'Test-JbProgressFrame')

"$pass passed, $fail failed"
exit $fail
