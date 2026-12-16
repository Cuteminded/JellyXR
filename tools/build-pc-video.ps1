param(
    [Parameter(Mandatory = $true)][string]$Python,
    [int]$Jobs = 8,
    [switch]$CompilerOnly
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$buildRoot = Join-Path $projectRoot 'build/desktop'
$dependencyRoot = Join-Path $buildRoot 'deps'
New-Item -ItemType Directory -Force $dependencyRoot | Out-Null
New-Item -ItemType File -Force (Join-Path $projectRoot 'build/.gdignore') | Out-Null

function Get-Dependency([string]$Name, [string]$Url, [string]$Hash, [string]$Directory, [string]$CacheRoot = $dependencyRoot) {
    New-Item -ItemType Directory -Force $CacheRoot | Out-Null
    $archive = Join-Path $CacheRoot $Name
    if (-not (Test-Path -LiteralPath $archive)) {
        Write-Host "Downloading $Name from $Url"
        try {
            Invoke-WebRequest -Uri $Url -OutFile $archive
        } catch {
            throw "Could not download $Name from ${Url}: $($_.Exception.Message)"
        }
    }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $Hash) {
        throw "Checksum mismatch for $Name. Remove the cached archive and retry."
    }
    $destination = Join-Path $CacheRoot $Directory
    if (-not (Test-Path -LiteralPath $destination)) {
        if ($Directory -eq 'mpv-lgpl') {
            New-Item -ItemType Directory $destination | Out-Null
            & tar -xf $archive -C $destination
        } else {
            & tar -xf $archive -C $CacheRoot
        }
        if ($LASTEXITCODE -ne 0) { throw "Could not extract $Name." }
    }
    return $destination
}

function Get-FFmpegDependency {
    $releaseUrl = 'https://api.github.com/repos/FFmpeg-Builds/FFmpeg-Builds/releases/tags/latest'
    $release = Invoke-RestMethod -Uri $releaseUrl -Headers @{ Accept = 'application/vnd.github+json' }
    $assets = @($release.assets | Where-Object { $_.name -cmatch '^ffmpeg-n8\.1[^/]*-win64-lgpl-shared-8\.1\.zip$' })
    if ($assets.Count -ne 1) {
        throw "Expected one Windows x64 LGPL shared FFmpeg 8.1 archive at $releaseUrl, found $($assets.Count)."
    }
    $asset = $assets[0]
    if ($asset.digest -cnotmatch '^sha256:([a-fA-F0-9]{64})$') {
        throw "Missing or invalid SHA256 digest for $($asset.name)."
    }
    $hash = $Matches[1]
    $cacheRoot = Join-Path $dependencyRoot "ffmpeg/$hash"
    $directory = [System.IO.Path]::GetFileNameWithoutExtension($asset.name)
    return Get-Dependency $asset.name $asset.browser_download_url $hash $directory $cacheRoot
}

$compilerRoot = Get-Dependency 'llvm.zip' `
    'https://github.com/mstorsjo/llvm-mingw/releases/download/20261006/llvm-mingw-20261006-ucrt-x86_64.zip' `
    '317492C456AA27EE607A5919F1D2D38DCDC1112516A24D0BF4B00D078F52D17A' 'llvm-mingw-20261006-ucrt-x86_64'
if ($CompilerOnly) { return $compilerRoot }
$cmakeRoot = Get-Dependency 'cmake.zip' `
    'https://github.com/Kitware/CMake/releases/download/v3.31.6/cmake-3.31.6-windows-x86_64.zip' `
    'D163CD3AB4959B0A53FA8988F2DDBD2E6C501658201E6A154386BAD9DBE4F836' 'cmake-3.31.6-windows-x86_64'
$bindingsRoot = Get-Dependency 'godot-cpp.zip' `
    'https://github.com/godotengine/godot-cpp/archive/refs/tags/godot-4.5-stable.zip' `
    '0316EA168750B5F4F1CAEA6457657A6C64241F890F78E2F042AEE4BE2B1085BF' 'godot-cpp-godot-4.5-stable'
$vulkanRoot = Get-Dependency 'vulkan-headers-1.4.321.zip' `
    'https://github.com/KhronosGroup/Vulkan-Headers/archive/refs/tags/v1.4.321.zip' `
    'CACE1D5832FC00287C9B10B27577C41033B2C86434E884EEF5C8DCEA098D5118' 'vulkan-headers-1.4.321'
$mpvRoot = Get-Dependency 'mpv-lgpl.zip' `
    'https://nightly.link/mpv-player/mpv/actions/runs/40835379230/libmpv-v0.41.0-dev-gcf764c61d-40835379230-x86_64-w64-mingw32-lgpl.zip' `
    '4AB059D0C6CE2FCCC239F14F54087F9411C60B680D40B7DCCA8CDA44EA6E8366' 'mpv-lgpl'
$ffmpegRoot = Get-FFmpegDependency

$cmake = Join-Path $cmakeRoot 'bin/cmake.exe'
$originalPath = $env:PATH
try {
    $env:PATH = (Join-Path $compilerRoot 'bin') + ';' + $env:PATH
    & $cmake --fresh -S (Join-Path $projectRoot 'native/pc') -B (Join-Path $buildRoot 'native') `
        -G 'MinGW Makefiles' '-DCMAKE_BUILD_TYPE=Release' '-DCMAKE_CXX_COMPILER=clang++' `
        "-DGODOT_CPP_PATH=$bindingsRoot" "-DMPV_ROOT=$mpvRoot" "-DFFMPEG_ROOT=$ffmpegRoot" "-DVULKAN_HEADERS_ROOT=$vulkanRoot" "-DPython3_EXECUTABLE=$Python"
    if ($LASTEXITCODE -ne 0) { throw 'PC video configuration failed.' }
    & $cmake --build (Join-Path $buildRoot 'native') --parallel $Jobs
    if ($LASTEXITCODE -ne 0) { throw 'PC video compilation failed.' }
} finally {
    $env:PATH = $originalPath
}

$pluginRoot = Join-Path $projectRoot 'addons/jellyxr_mpv'
New-Item -ItemType Directory -Force (Join-Path $pluginRoot 'bin') | Out-Null
Copy-Item (Join-Path $buildRoot 'native/jellyxr_mpv.dll') (Join-Path $pluginRoot 'bin')
Copy-Item (Join-Path $mpvRoot 'libmpv-2.dll') (Join-Path $pluginRoot 'bin')
foreach ($library in 'avcodec-62.dll', 'avformat-62.dll', 'avutil-60.dll', 'swscale-9.dll', 'swresample-6.dll') {
    Copy-Item (Join-Path $ffmpegRoot "bin/$library") (Join-Path $pluginRoot 'bin')
}
Copy-Item (Join-Path $projectRoot 'native/pc/jellyxr_mpv.gdextension') $pluginRoot
$licenses = Join-Path $buildRoot 'licenses'
New-Item -ItemType Directory -Force $licenses | Out-Null
Copy-Item (Join-Path $mpvRoot 'LICENSE.LGPL') (Join-Path $licenses 'mpv-lgpl.txt')
Copy-Item (Join-Path $ffmpegRoot 'LICENSE.txt') (Join-Path $licenses 'ffmpeg-lgpl.txt')
Copy-Item (Join-Path $projectRoot 'third_party/licenses/GPL-3.0.txt') $licenses
Copy-Item (Join-Path $bindingsRoot 'LICENSE.md') (Join-Path $licenses 'godot-cpp.txt')
Copy-Item (Join-Path $projectRoot 'LICENSE') (Join-Path $licenses 'jellyxr.txt')
Copy-Item (Join-Path $projectRoot 'LICENSING.md') $licenses
& $Python (Join-Path $PSScriptRoot 'inspect-playback-libraries.py') --bin-directory (Join-Path $pluginRoot 'bin') --output (Join-Path $buildRoot 'library-report.json')
if ($LASTEXITCODE -ne 0) { throw 'LGPL library verification failed.' }
Write-Host "PC video plugin built in $pluginRoot"
