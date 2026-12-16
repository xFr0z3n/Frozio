<p align="center">
  <img src="Resources/logo.png" width="128" alt="Frozio">
</p>

<h1 align="center">Frozio</h1>

<p align="center">
  <b>A complete redesign of NaviMus, the Subsonic / Navidrome player for iOS.</b><br>
  Liquid Glass interface · rebuilt player · word-by-word lyrics · animated artwork · fully customisable
</p>

<p align="center">
  <img alt="iOS 17+" src="https://img.shields.io/badge/iOS-17.0%2B-000000?style=flat-square&logo=apple&logoColor=white">
  <img alt="NaviMus 1.6.2" src="https://img.shields.io/badge/NaviMus-1.6.2-37F200?style=flat-square">
  <img alt="Version 1.0.0" src="https://img.shields.io/badge/version-1.0.0-informational?style=flat-square">
  <a href="LICENSE"><img alt="GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue?style=flat-square"></a>
  <a href="../../actions/workflows/build.yml"><img alt="Build" src="https://img.shields.io/github/actions/workflow/status/xFr0z3n/Frozio/build.yml?style=flat-square&label=build"></a>
</p>

<p align="center">
  <a href="#overview">Overview</a> ·
  <a href="#customisation">Customisation</a> ·
  <a href="#compatibility">Compatibility</a> ·
  <a href="#installation">Installation</a> ·
  <a href="#building-from-source">Building</a> ·
  <a href="#credits">Credits</a>
</p>

---

## Overview

Frozio is injected into NaviMus and replaces its interface piece by piece while leaving its library, playback and server connection untouched. Every part of the redesign is optional and configurable, so NaviMus can be anything from lightly refined to completely rebuilt.

| Area | What Frozio provides |
|---|---|
| **Interface** | Liquid Glass on iOS 26 with matching materials on iOS 17–25, a global accent colour, and redesigned album, playlist and artist pages that appear fully loaded |
| **Player** | A rebuilt full player and mini player with interactive open and close, four backgrounds, animated artwork and audio-reactive visualizers |
| **Lyrics** | Synced, word-by-word lyrics from eight online sources with strict song matching, offline storage, translation and pronunciation |
| **Library** | Additional sorting, a reorderable tab bar, artist blocking and fixes for NaviMus's own list issues |
| **Extras** | A pure black OLED keyboard and Volume Boost up to 2000 % |

All settings live in Frozio's own panel, opened from the Frozio button on NaviMus's **Settings** tab; the most used ones are also available from the player's **⋯** menu. Settings can be exported, imported and reset.

## Customisation

### Appearance

| Setting | Options |
|---|---|
| Redesigned look | On / off, app-wide |
| Accent colour | Any colour, optionally applied to NaviMus's own screens |
| Tab order | Any order of NaviMus's tabs, or its default |
| Snappy | Pages, sheets and the player open instantly, without animation |
| App icon | Cyan · White |

### Player

| Setting | Options |
|---|---|
| Background | Fluid · Blurred cover · Colours · Cover, with Fluid's motion adjustable |
| Artwork | Cover art · Animated · Visualizer · Auto |
| Visualizer | Bars · Nebula · Halo · Poster · Cut · Shuffle |
| Animated artwork | Full screen or in place of the cover, per-album video assignment, bulk download |
| Controls | Shuffle, repeat, times, AirPlay, sleep timer, lyrics, queue and ⋯, each shown or hidden |
| Action button | Add to Playlist · Download · Love, beside the title, in the mini player and on album pages |
| Button after Next | Sleep timer · Repeat |
| Details | Album name at the top, explicit badge, smaller cover when paused, haptic feedback, playback speed |
| Mini player | Each button, the progress line, and a round or square cover |
| Power | Background effects lower their frame rate when the device is warm |

### Lyrics

| Setting | Options |
|---|---|
| Sources | NaviMus, your server, LRCLIB, Musixmatch, LyricsPlus, NetEase, QQ Music, KuGou, BiniLyrics, Unison, or an imported `.lrc` file; selectable per song |
| Matching | Every result is checked against title, artist and duration: a song shows its own lyrics or none |
| Display | Word by word, simulated word timing for line-synced lyrics, instrumental-break indicators, duets and background vocals |
| Look | Presets Frozio · Apple Music · Large · Compact · Calm · Vivid; sliders for text size, line spacing, blur and glow, with a live preview |
| Style | Default · Accent |
| Translation | Google Translate (133 languages), on-device offline translation with downloadable language packs, or Apple Translate on iOS 18 and later |
| Pronunciation | Romanisation of non-Latin scripts |
| Behaviour | Lyrics take over the player while you listen, appear on the lock screen and are stored for offline use |

### Pages and library

| Setting | Options |
|---|---|
| Album pages | Redesigned layout, shuffle and action button beside Play, fade in when ready |
| Playlist pages | Album-style layout with artwork for every song |
| Artist pages | Album-style header with artist image, statistics, shuffle, Play and favourite |
| Navigation bar | Glass behind back, ⋯, sort and filter buttons; back button without the page title |
| Sorting | Year (newest or oldest first) and Favourites for albums |
| Tabs | Tap the current tab to return to its first page; always start on Home |
| Blocked artists | Songs by blocked artists are skipped automatically |
| Library cache | Kept on the device, as required for re-signed installs |

### Extras

| Setting | Options |
|---|---|
| OLED keyboard | Pure black keyboard throughout the app (on by default) |
| Volume Boost | 0–2000 %, opened by an edge swipe or by shaking, with adjustable sensitivity, haptics and level memory (off by default) |

## Compatibility

| Requirement | Supported |
|---|---|
| iOS | 17.0 or later; Liquid Glass on iOS 26 |
| NaviMus | 1.6.2 (178) · 1.6.1 (173) |
| Server | Any Subsonic-compatible server: Navidrome, Gonic, Airsonic, Ampache and others |

Frozio verifies the exact NaviMus binary at launch. On any other version it stays inactive and NaviMus runs unmodified.

## Installation

Frozio does not distribute NaviMus. It is injected into a decrypted NaviMus IPA that you provide.

1. **Fork** this repository.
2. **Provide the IPA**: upload a decrypted NaviMus 1.6.2 IPA as an asset to a draft release named `ipa-source` in your fork, or host it at a direct download URL.
3. **Build**: run **Actions → Build, inject, sign and release Frozio**, passing `ipa_url` if you host the IPA yourself.
4. **Download** the IPA from the draft release **Frozio build _n_** in your fork.
5. **Install** it with the signing tool of your choice: Sideloadly, AltStore, Feather, ESign or similar.

<details>
<summary><b>Signing in CI</b></summary>
<br>

Set all five repository secrets and the workflow signs the IPA itself:

| Secret | Content |
|---|---|
| `BUILD_CERTIFICATE_BASE64` | Apple certificate as a base64-encoded `.p12` |
| `P12_PASSWORD` | Password of the `.p12` |
| `PROVISIONING_PROFILE_BASE64` | Base64-encoded `.mobileprovision` for the app or a wildcard App ID |
| `TEAM_ID` | 10-character Team ID matching the profile |
| `KEYCHAIN_PASSWORD` | Any random string for the temporary CI keychain |

</details>

> [!NOTE]
> Re-signed apps cannot use iCloud. Frozio keeps NaviMus's library on the device, so adding a server works as it does in the App Store version.

## Building from source

Release builds are produced exclusively by GitHub Actions, so every IPA comes from the same toolchain. For local development on macOS:

```bash
scripts/setup_mac.sh     # verifies Xcode, Theos, ldid and insert_dylib
make FROZIO_DEBUG=1      # builds Frozio.dylib exactly as CI does
make -C Harness run      # runs Frozio's interface in the iOS Simulator
```

NaviMus ships as an arm64 device binary and does not run in the Simulator. The harness covers Frozio's own interface; hooks into NaviMus require a device build.

| Directory | Contents |
|---|---|
| `Source/Core` | Version gate, hooking and logging |
| `Source/Redesign` | Interface, player, pages and lyrics display |
| `Source/Lyrics` | Lyrics sources, translation and lock-screen lyrics |
| `Source/Settings` | Frozio's settings panel |
| `Source/Extras` | OLED keyboard and Volume Boost |
| `Harness` | Simulator host for Frozio's interface |
| `docs` | [Feature log](docs/FEATURES.md), [design decisions](docs/DECISIONS.md), [layout](docs/LAYOUT.md), [licences](docs/LICENSES.md) |

## Support

Report problems through the [issue tracker](../../issues/new/choose). The bug report form asks for the Frozio and iOS versions and the steps to reproduce; a screen recording helps considerably.

## Credits

| Project | Contribution | Licence |
|---|---|---|
| [taurus](https://github.com/xFr0z3n/taurus) | Settings framework, lyrics sources, word-by-word lyrics | GPL-3.0 |
| [Retrine](https://github.com/oneulddu/Retrine) | Lyrics look, translation, Colours background | GPL-3.0 |
| [FrozenMusic](https://github.com/xFr0z3n/FrozenMusic) | Offline translation | GPL-3.0 |
| [Kawarp](https://github.com/better-lyrics/kawarp) by Better Lyrics | Fluid background | MIT |
| VolumeBoostYT by vasirakcalgux | Volume Boost | MIT |
| ichitaso | OLED keyboard technique (reimplemented) | — |

Every adapted file is listed with its origin in [docs/LICENSES.md](docs/LICENSES.md).

## License

Frozio is free software released under the [GNU General Public License v3.0](LICENSE).

Frozio is an independent project and is not affiliated with or endorsed by the developer of NaviMus. All trademarks belong to their respective owners.
