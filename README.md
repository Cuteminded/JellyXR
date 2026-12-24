<img src="assets/logo/jellyxr-wordmark.png" alt="jellyXR" style="width:400px;"/>

Watch your Jellyfin movies and shows on a virtual screen in VR.

jellyXR is a free, open source app for browsing your Jellyfin library and watching videos in VR. Choose a title and position the screen where you want it. Your Jellyfin server supplies the movies and shows.

## From JellyQuest to jellyXR

This project started as **JellyQuest**, a Jellyfin VR app for the Quest. I renamed it **jellyXR** because I want the app to work across multiple VR and AR devices, without tying its name to a single headset or platform.

The goal is to support standalone headsets and devices connected to a PC. Support depends on each device's capabilities and testing. The hardware status table below shows what has been tested.

## Will it be available in a store?

Yes!, we plan to make jellyXR available on the Steam Store and we expect to release it late Q2 early Q3 of 2027.

Other stores may be considered in the future depending on demand and feasibility.

## Documentation

- [Install and start](INSTALLATION.md)
- [Using jellyXR](USAGE.md)
- [Build from source, tests, and code layout](DEVELOPMENT.md)
- [Contributing](CONTRIBUTING.md)
- [Licence and attribution](LICENSING.md)

## Hardware status
> Untested / unlisted hardware may still work, but it has not been verified

### Standalone headsets
| Device | Status | Build |  |
|---|---|---|---|
| [Quest 1](https://www.meta.com/quest) | Working | Quest 1 | Testing depends on access to a borrowed headset. |
| [Quest 3](https://www.meta.com/quest) | Working  | Android ||
| [Steam Frame](https://store.steampowered.com/hardware/steamframe) | Working | Linux ARM64 | [More details](hardware_status/SteamFrame.md) |

### SteamVR
| Runtime | Status | Build |  |
|---|---|---|---|
| [SteamVR](https://store.steampowered.com/steamvr) | Working | Linux x64 | Also tested on a Steam Machine. |
| [SteamVR](https://store.steampowered.com/steamvr) | Working | Windows X64 ||

#### Hardware through SteamVR
| Device | Status | Build |  |
|---|---|---|---|
| [PSVR 2](https://www.playstation.com/ps-vr2) | Working | Windows X64 | Tested by [@jpablomsan](https://github.com/jpablomsan) |
| [Windows Mixed Reality](https://en.wikipedia.org/wiki/Windows_Mixed_Reality) | Working | Windows X64 | Tested with [Oasis driver](https://store.steampowered.com/app/3824490) |

### Upcoming devices
| Device | Status | Notes |
|---|---|---|
| [Xreal aura](https://www.xreal.com/aura) | Waiting for device | Not yet released in Europe |

To report results for a listed or unlisted device, [Open an issue](https://github.com/Cuteminded/JellyXR/issues/new?template=hardware-testing.md).

## Licence

jellyXR is licensed under [Apache License, Version 2.0](LICENSE)
Third-party components retain their own licenses. See [Licence and attribution](LICENSING.md) for details.

## Usage of AI

AI serves as a development aid, not as a replacement for human development. Project decisions, implementation and final review remain under my control

AI is used in jellyXR for some supporting tasks, such as 
- Writing test scripts
- Generating temporary placeholder media
- Summarizing lengthy crash logs to assist with debugging
