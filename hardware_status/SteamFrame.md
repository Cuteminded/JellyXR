# Steam Frame

## Video decoding

| Format | Status | Support on Steam Frame | |
| --- | --- | --- | --- |
| H.264, 8-bit | Hardware decoding | GPU copy works. |
| AV1 Main, 8-bit 4:2:0 | Hardware decoding | Requires `AV01` and `NV12` capture. ||
| AV1 Main, 10-bit 4:2:0 | Hardware decoding | Verified at 4K. Requires `AV01` and linear `P010` capture. ||
| HEVC Main, 8-bit 4:2:0 | Hardware decoding | GPU copy works, including at 4K60. Some 8K streams may fall back to software decoding because Iris can reject a stream even when its resolution is within the advertised range. ||
| HEVC Main 10, 4:2:0 | Hardware decoding | Verified at 4K. Requires linear `P010` capture. ||
| HEVC 4:2:2 | Software decoding | Verified with a 10-bit sample. ||

## Image warping with foveated rendering

On the native frame version of the app, menus and video can warp when you move your head. The build after the v0.2.3 update includes foveated rendering. 
Godot reproduced similar warping on Steam Frame with foveated subsampling enabled. [Godot issue #124520](https://github.com/godotengine/godot/issues/124520)

The frame version disables foveated rendering by default as a workaround.
