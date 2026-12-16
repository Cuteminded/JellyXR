param(
    [string]$Python = 'python',
    [ValidateRange(1, 256)][int]$Jobs = 8
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$editor = Join-Path $projectRoot 'godot-editor'
$stage = Join-Path $projectRoot 'build/desktop/godot-video/editor'
$binary = 'godot.windows.editor.x86_64.llvm'

function Assert-EditorClosed {
    $running = Get-Process -Name "$binary*" -ErrorAction SilentlyContinue | Where-Object { $_.Path -and (Split-Path $_.Path) -eq $editor }
    if ($running) { throw 'Close the jellyXR Godot editor before updating it.' }
}

function Test-EditorBuild {
    $test = Join-Path $projectRoot 'tests/test_d3d11_bridge.gd'
    $log = Join-Path $stage 'verification.log'
    Set-Content -LiteralPath (Join-Path $stage 'project.godot') -Value 'config_version=5' -Encoding Ascii
    & (Join-Path $stage "$binary.console.exe") --headless --xr-mode off --audio-driver Dummy --path $stage --log-file $log --script $test
    if ($LASTEXITCODE -ne 0 -or !(Select-String -LiteralPath $log -SimpleMatch 'render-graph adapters: PASS' -Quiet)) {
        throw "Godot video adapter verification failed. See $log."
    }
}

Assert-EditorClosed
& (Join-Path $PSScriptRoot 'build-godot-windows-video.ps1') -Python $Python -Jobs $Jobs -Target editor -OutputRoot $stage
Test-EditorBuild
Assert-EditorClosed

New-Item -ItemType Directory -Force $editor | Out-Null
foreach ($marker in '.gdignore', '_sc_') {
    $path = Join-Path $editor $marker
    if (!(Test-Path -LiteralPath $path)) { New-Item -ItemType File -Path $path | Out-Null }
}
foreach ($file in "$binary.exe", "$binary.console.exe", 'LICENSE.txt', 'COPYRIGHT.txt') {
    Copy-Item -LiteralPath (Join-Path $stage $file) -Destination $editor -Force
}
$launcher = Join-Path $editor 'Open-jellyXR.cmd'
if (!(Test-Path -LiteralPath $launcher)) {
    $command = 'start "jellyXR patched Godot editor" "%~dp0' + $binary + '.exe" --editor --path "%~dp0.."'
    Set-Content -LiteralPath $launcher -Value '@echo off', $command -Encoding Ascii
}
Write-Host "Godot editor ready. Launch it with $launcher"
