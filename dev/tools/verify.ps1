param(
    [string]$Godot = "${env:ProgramFiles(x86)}\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe",
    [string]$Filter = ".*",
    [switch]$SourceOnly
)
$ErrorActionPreference = 'Stop'
Push-Location (Resolve-Path "$PSScriptRoot/../..")
$prior = $env:APPDATA
try {
    if (!(Test-Path -LiteralPath $Godot)) { throw "Specify the path to Godot 4.8 with -Godot" }
    $folder = "$PWD/.godot/verification"
    New-Item -ItemType Directory -Force -Path $folder | Out-Null
    $env:APPDATA = "$folder/user"
    $tests = @(Get-ChildItem dev/tests -Filter '*_check.gd' -File | Where-Object { $_.BaseName -match $Filter })
    if ($SourceOnly) {
        $standalone = 'gasp_motor_parity_check', 'gasp_mover_check', 'gasp_play_rate_check'
        $tests = @($tests | Where-Object { $_.BaseName -in $standalone })
    }
    if (!$tests.Count) { throw "No matching GASP checks" }
    if (!$SourceOnly) {
        foreach ($asset in Get-Content -LiteralPath 'dev/tools/local-data.txt') {
            if (!(Test-Path -LiteralPath $asset -PathType Leaf)) {
                throw "Missing $asset. See docs/gasp-port.md or use -SourceOnly."
            }
        }
        & $Godot --headless --path . --import --log-file "$folder/import.log" -- --no-mouse-capture 2>&1 | Out-Null
        if ($LASTEXITCODE -or (Select-String -Path "$folder/import.log" -Pattern '^ERROR|SCRIPT ERROR')) { throw "Import failed, see $folder/import.log" }
    }
    $failures = 0
    foreach ($test in $tests) {
        $file = "$folder/$($test.BaseName).log"
        & $Godot --headless --fixed-fps 60 --path . --script "res://dev/tests/$($test.Name)" --quit-after 32000 --log-file $file -- --no-mouse-capture 2>&1 | Out-Null
        $code = $LASTEXITCODE
        $errors = @(Select-String -LiteralPath $file -Pattern '^ERROR|SCRIPT ERROR')
        if ($code -or $errors.Count) {
            $failures++
            Write-Output "FAIL  $file"
        } else {
            Write-Output "PASS  $($test.BaseName)"
        }
    }
    if ($failures) { throw "$failures checks failed in $folder" }
    Write-Output "$($tests.Count) passed. Logs in $folder"
} finally {
    $env:APPDATA = $prior
    Pop-Location
}
