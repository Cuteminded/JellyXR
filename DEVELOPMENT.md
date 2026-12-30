# Development

Install Godot 4.7.2 and its matching export templates. Add `godot` to your `PATH` and run commands from the project root.

Build the native video plugin for your platform before importing the project. Close jellyXR before rebuilding the plugin.

## Build the Quest APKs

1. Install JDK 17, Android SDK platforms 35 and 36, and Android SDK Build Tools 36.1.0. Accept the Android SDK licenses.
2. Set the Android SDK and Java SDK paths in Godot's editor settings.
3. Select **Project > Install Android Build Template**.

Both scripts build the Android video plugin and export `dist/JellyXR-android.apk` and `dist/JellyXR-quest1.apk`. Use the same signing key as GitHub Actions to keep local and release builds compatible for updates.

The scripts download and verify Godot OpenXR Vendors for Quest passthrough. Godot's Gradle wrapper downloads Gradle 9.9.4 on the first build.

### Release builds on Linux

Install `curl`, `unzip`, and `sha256sum`. Run these commands in Bash.

```sh
export JAVA_HOME='/path/to/jdk-17'
export ANDROID_HOME='/path/to/android-sdk'
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH='/path/to/shared/android.keystore'
export GODOT_ANDROID_KEYSTORE_RELEASE_USER='Cuteminded'
read -rsp 'Release keystore password: ' GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD; echo
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
GODOT='/path/to/godot' bash tools/build-android.sh
```

Omit `GODOT` if `godot` is on your `PATH`. The script uses `ANDROID_SDK_ROOT` if `ANDROID_HOME` is unset.

### Debug builds on Windows

The PowerShell script signs debug APKs with the debug key. Save the release keystore as `.signing/jellyxr-release.keystore` and its password as `.signing/release-password.txt`. Git ignores both files. To use different paths, pass `-SigningKeystore` and `-SigningPasswordFile`.

```powershell
./tools/build-android.ps1 -Godot 'C:/tools/godot.exe' -AndroidSdk 'C:/tools/android-sdk' -JavaHome 'C:/tools/jdk-17'
```

## Build on Windows

Install Python 3.12 with `pip`. Make sure `python` and `tar` are on your `PATH`. The build scripts download the compiler, Godot source, and LGPL playback libraries into `build/desktop`.

In PowerShell, build the plugin and the custom Godot template that the Windows release preset requires.

```powershell
$python = (Get-Command python).Source
./tools/build-pc-video.ps1 -Python $python
./tools/build-godot-windows-video.ps1 -Python $python -Jobs 4
godot --headless --xr-mode off --path . --editor --import --quit
New-Item -ItemType Directory -Force dist/windows | Out-Null
godot --headless --xr-mode off --path . --export-release 'Windows' dist/windows/jellyxr.exe
```

The scripts write the plugin to `addons/jellyxr_mpv` and the template to `build/desktop/templates/godot-video.windows.x86_64.exe`.

In the same PowerShell session, copy the licenses and generate a report for the exported DLLs.

```powershell
Copy-Item build/desktop/licenses dist/windows/ -Recurse -Force
Copy-Item build/desktop/templates/godot-license.txt, build/desktop/templates/godot-copyright.txt dist/windows/licenses/ -Force
& $python tools/inspect-playback-libraries.py --bin-directory dist/windows --output dist/windows/library-report.json
```

Keep all files in `dist/windows` together. See [Licensing](LICENSING.md) for redistribution requirements.

## Build on Linux x64 or ARM64

Build natively on the target architecture with CMake 3.24 or newer. On Ubuntu 24.04, install these packages for the video plugin and the custom Godot VAAPI template.

```sh
sudo apt-get update
sudo apt-get install --no-install-recommends build-essential cmake pkg-config python3 scons curl unzip \
    libmpv-dev libavcodec-dev libavformat-dev libavutil-dev libswscale-dev libva-dev libdrm-dev libvulkan-dev \
    libpulse-dev libasound2-dev libegl1-mesa-dev libgl1-mesa-dev libx11-dev libxi-dev libxrandr-dev \
    libxinerama-dev libxcursor-dev libwayland-dev wayland-protocols libxkbcommon-dev libdbus-1-dev \
    libfontconfig1-dev libspeechd-dev
```

Both packages use the same template. Build it once and stay in the same shell so `ARCH` and `EXPORT_PRESET` remain set.

```sh
case "$(uname -m)" in
    x86_64) ARCH=x86_64; EXPORT_PRESET='Linux x64' ;;
    aarch64|arm64) ARCH=arm64; EXPORT_PRESET='Linux ARM64' ;;
esac
bash tools/build-godot-vaapi.sh "$PWD" "$PWD/build/linux/godot-vaapi/$ARCH" "$PWD/build/linux/godot-vaapi-source" "$ARCH"
```

If the template build fails, check `build/linux/godot-vaapi/<arch>/godot-build.log`.

Choose either package below. Both builds overwrite the plugin in `addons/jellyxr_mpv` before importing the project.

### Package a build with system libraries

The tar archive requires libmpv with API version 2 and FFmpeg 6 or newer on the host.

```sh
bash tools/build-pc-video.sh
godot --headless --xr-mode off --path . --editor --import --quit
output="dist/linux-$ARCH"
mkdir -p "$output"
godot --headless --xr-mode off --path . --export-release "$EXPORT_PRESET" "$output/jellyxr.$ARCH"
chmod +x "$output/jellyxr.$ARCH"
cp -r "build/linux/$ARCH/licenses" "$output/"
cp LICENSE "$output/licenses/jellyxr.txt"
cp LICENSING.md "$output/licenses/"
tar -czf "dist/JellyXR-linux-$ARCH.tar.gz" -C "$output" .
```

Keep the executable and the decoder's `.so` file together when you unpack the archive.

### Package an AppImage

The AppImage bundles its playback libraries. Install the extra dependencies and use `--lgpl` to build the pinned versions from source.

```sh
sudo apt-get install --no-install-recommends patch patchelf meson ninja-build nasm libass-dev libplacebo-dev \
    libgnutls28-dev libdav1d-dev libluajit-5.1-dev file desktop-file-utils
bash tools/build-pc-video.sh --lgpl
godot --headless --xr-mode off --path . --editor --import --quit
output="dist/linux-$ARCH-lgpl"
mkdir -p "$output"
godot --headless --xr-mode off --path . --export-release "$EXPORT_PRESET" "$output/jellyxr.$ARCH"
chmod +x "$output/jellyxr.$ARCH"
cp -r "build/linux/$ARCH-lgpl/licenses" "$output/"
cp LICENSE "$output/licenses/jellyxr.txt"
cp LICENSING.md "$output/licenses/"
bash tools/package-linux-appimages.sh "$ARCH" "$output"
```

The script writes `dist/JellyXR-linux-<arch>.AppImage`. The host supplies the graphics drivers, VAAPI, OpenXR, and the C++ runtime.

## Run the app during development

Open `project.godot` in Godot or use the desktop preview to sign in and browse your library.

```sh
godot --path . --xr-mode off
```

On Windows and Linux, jellyXR falls back to OpenGL if Vulkan fails to start. Use `gl_compatibility` to select OpenGL manually.

```sh
godot --path . --rendering-method gl_compatibility
```

Video playback in jellyXR requires a headset. Connect it and start its OpenXR runtime before launching the app. See [installation](INSTALLATION.md) for runtime setup and [usage](USAGE.md) for controls.

## Add an OpenXR controller profile

1. Add the controller's interaction profile in Godot's OpenXR Action Map editor.
2. Bind the aim and grip poses, trigger value, and thumbstick for pointing, selection, and scrolling. Reuse existing actions unless a button needs its own mapping.
3. Register the profile path in `scripts/core/controller_bindings.gd`. Include a display name, a unique configuration section, the remappable `hand/action` keys, and any default shortcuts.
4. Compare the button names in the OpenXR render model with those in `scripts/ui/controller_diagram_model.gd`. Add aliases for any names jellyXR doesn't recognize.
5. On the headset, check the profile name under **Settings > Info**. Test pointer navigation and the shortcuts listed under **Settings > Controls**.

jellyXR selects a profile for each hand using its active OpenXR tracker. If OpenXR provides no model, VR and Controls use `scripts/vr/generic_controller.gd`. Controls also uses this model if it can't identify any buttons.

## Run the core and HTTP tests

After building the native video plugin, import the project and run the tests.

```sh
godot --headless --xr-mode off --path . --editor --import --quit
godot --headless --xr-mode off --path . --script tests/test_core.gd
godot --headless --xr-mode off --path . --script tests/test_360_video.gd
godot --headless --xr-mode off --path . --script tests/test_http.gd
godot --headless --xr-mode off --path . --script tests/test_autoplay.gd
godot --headless --xr-mode off --path . --script tests/test_player_return.gd
godot --headless --xr-mode off --path . --script tests/test_player_tooltips.gd
godot --headless --xr-mode off --path . --script tests/test_tracks.gd
godot --headless --xr-mode off --path . --script tests/test_player_loading.gd
godot --headless --xr-mode off --path . --script tests/test_photos.gd
godot --headless --xr-mode off --path . --script tests/test_library_folders.gd
```

## Test PC video

The examples use Windows paths. On Linux, use `python3` and adjust the Godot and FFmpeg paths.

The Python tests require FFmpeg. For buffering tests, keep `ffprobe` beside the FFmpeg executable.

### Decoder and streaming

```powershell
godot --headless --xr-mode off --path . --script tests/test_pc_video.gd
python tests/test_pc_streaming.py --godot 'C:/path/to/godot_console.exe'
```

### GPU playback and transitions

These tests need a graphics context. Run them without `--headless`.

```powershell
godot --xr-mode off --rendering-method gl_compatibility --path . --script tests/test_pc_gpu_video.gd
godot --xr-mode off --rendering-method mobile --rendering-driver vulkan --path . --script tests/test_pc_gpu_video.gd
godot --xr-mode off --rendering-method gl_compatibility --path . --script tests/test_pc_video_transitions.gd
godot --xr-mode off --rendering-method mobile --rendering-driver vulkan --path . --script tests/test_pc_video_transitions.gd
godot --xr-mode off --rendering-method mobile --rendering-driver vulkan --path . --script tests/test_pc_yuv_material.gd
python tests/test_pc_vulkan.py --godot 'C:/path/to/godot_console.exe' --ffmpeg 'C:/path/to/ffmpeg.exe'
python tests/test_pc_hdr.py --godot 'C:/path/to/godot_console.exe' --ffmpeg 'C:/path/to/ffmpeg.exe'
python tests/test_pc_streaming.py --godot 'C:/path/to/godot_console.exe' --vulkan
```

The transition test checks for a black screen before playback and after stopping. It also checks that the video appears when reopened.

The Vulkan and HDR tests generate clips to check color conversion and HDR-to-SDR tone mapping. The YUV material test checks decoder padding, rotation, and the boundary between the left and right images.

The Vulkan video material samples decoded YUV planes directly. It converts colors and applies HDR tone mapping while drawing the screen or panorama, without an intermediate full-resolution RGBA texture.

The player copies compatible hardware frames to Vulkan textures on the GPU. Other frames pass through system memory. OpenGL and software playback use the RGB material.

### Performance

Use a clip at least 21 seconds long. After a one-second warm-up, this example checks for an average of at least 57 fps over 20 seconds.

```powershell
godot --xr-mode off --rendering-method mobile --rendering-driver vulkan --path . --script tests/test_pc_video_performance.gd -- --video='C:/videos/8k.mp4' --seconds=20 --minimum-fps=57
```

The test reports frame rate, dropped frames, decoding and transfer times, and main-loop frame times. It doesn't measure SteamVR performance.

### Buffering and recovery

Use a video with audio that lasts at least 20 seconds.

```powershell
python tests/test_pc_video_recovery.py --godot 'C:/path/to/godot_console.exe' --ffmpeg 'C:/path/to/ffmpeg.exe' --video 'C:/videos/8k-with-audio.mp4'
python tests/test_pc_video_recovery.py --godot 'C:/path/to/godot_console.exe' --ffmpeg 'C:/path/to/ffmpeg.exe' --video 'C:/videos/8k-with-audio.mp4' --expect-buffer-free
```

The first command checks recovery, audio sync, and manual pause during a stream interruption. With `--expect-buffer-free`, playback should continue through a short interruption using buffered data.

If you omit `--video`, the test generates a 4K HEVC clip with FFmpeg's NVIDIA NVENC encoder.

### Headset playback

Start SteamVR and connect your headset. The test loops a stereo clip for two minutes.

```sh
godot --rendering-method mobile --rendering-driver vulkan --path . --script tests/test_steamvr_video.gd
```

Close one eye at a time. Your left eye should see `LEFT` and your right eye should see `RIGHT`. Press A to open the playback controls. If you're signed in, press B to browse the library during playback.

To test OpenGL, replace `--rendering-method mobile --rendering-driver vulkan` with `--rendering-method gl_compatibility`.

Desktop and headless tests can't verify headset tracking, controller behavior, stereo output, or VR playback performance.

### Playback logs

Start SteamVR, then run the exported Windows app in PowerShell to record a Vulkan playback log.

```powershell
New-Item -ItemType Directory -Force logs | Out-Null
$env:JELLYXR_VIDEO_STATS = '1'
.\dist\windows\jellyxr.exe --rendering-method mobile --rendering-driver vulkan --log-file (Join-Path $PWD 'logs/vulkan-playback.log')
```

To troubleshoot playback with the software renderer, set `JELLYXR_PC_RENDERER=software`. Remove access tokens and private server details before sharing logs.

## Check 180° and 360° rendering

```sh
godot --xr-mode off --path . --script tests/capture_360.gd
```

Check the previews in `dist`. Each eye should see the correct half of a top-bottom video. The area behind a 180° video should stay dark. These test panoramas don't cover Android textures or headset stereo output.

## GitHub Actions

Each workflow uploads its packages as build artifacts. GitHub Actions keeps them for 1 day.

The [Android workflow](.github/workflows/build-android.yml) needs two repository secrets to sign both APKs.

- Set `ANDROID_KEYSTORE_BASE64` to the Base64-encoded signing keystore.
- Set `ANDROID_KEYSTORE_PASSWORD` to the keystore password.

The [Windows](.github/workflows/build-windows.yml), [Linux tar](.github/workflows/build-linux-tar.yml), and [Linux AppImage](.github/workflows/build-linux-appimage.yml) workflows need no repository secrets.

Run the [playback tests](#test-pc-video) separately.

## Code layout

- `scripts/jellyfin` handles the server API and requests playback streams.
- `scripts/vr` manages environments, controller pointers, and recentering.
- `scripts/player` selects the Android or PC VR player.
- `native/android` contains the Android decoder.
- `native/pc` contains the libmpv OpenGL renderer and the FFmpeg Vulkan decoder.
- `scripts/core` contains screen settings and stereo geometry.
