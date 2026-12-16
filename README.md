<p align="center">
  <img src="Resources/logo.png" width="140" alt="Frozio">
</p>

<h1 align="center">Frozio</h1>

<p align="center">
  A redesign and feature tweak for <b>NaviMus</b>, the Subsonic / Navidrome music player for iOS.<br>
  Liquid Glass look, a rebuilt player, word-by-word lyrics, animated covers and much more, all switchable in its own settings.
</p>

<p align="center">
  <img alt="iOS 17+" src="https://img.shields.io/badge/iOS-17.0%2B-000000?logo=apple&logoColor=white">
  <img alt="NaviMus 1.6.2" src="https://img.shields.io/badge/NaviMus-1.6.2-37F200">
  <a href="LICENSE"><img alt="GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue"></a>
  <a href="../../actions/workflows/build.yml"><img alt="Build" src="https://github.com/xFr0z3n/Frozio/actions/workflows/build.yml/badge.svg"></a>
</p>

---

## Features

### Player
- **Rebuilt full player and mini player**: Liquid Glass on iOS 26, matching materials on iOS 17–25.
- **Backgrounds**: Fluid (moving artwork colours), Blurred Cover, Colours, or the plain cover. Switch from the player's ⋯ menu.
- **Animated covers**: looping video covers from your own server, behind the player or in the cover; a manager to see, change and download them all at once.
- **Smooth open and close** from the mini player, following your finger; or **Snappy** for instant pages, sheets and player.
- **Your buttons**: Add to Playlist, Download or Love beside the title, after Next, in the mini player and beside Play on albums.
- Haptics, playback speed, sleep timer, the queue in the player, explicit badges.

### Lyrics
- **Synced lyrics everywhere**: NaviMus's own, your server's, and online sources (LRCLIB, Musixmatch, LyricsPlus, NetEase, QQ Music, KuGou, BiniLyrics, Unison) or your own `.lrc` file; a per-song source choice.
- **Always the right song**: every result is checked against title, artist and length; no lyrics rather than wrong ones. Found lyrics are kept on the phone and work offline.
- **Word by word** with a soft sweep, breathing dots in instrumental breaks, duets and backing vocals.
- **Translation** into every language Google offers, on the phone **offline** (downloadable languages), or with Apple Translate on iOS 18 and later. **Pronunciation** in Latin letters for other scripts.
- **Your look**: styles, presets (Apple Music, Large, Compact, Calm, Vivid…) and sliders for size, spacing, blur and glow, with a live preview.
- Lyrics take over the player when you just listen, and show on the **lock screen**.

### Pages and library
- Redesigned **album, playlist and artist pages**, appearing complete in one go.
- More album sorts (year, newest first, favourites), a reorderable **tab bar**, your **accent colour** across the app.
- Blocked artists, fixes for wrong covers in lists, and an alternate white app icon.

### Extras
- **OLED keyboard**: a pure black keyboard (on by default).
- **Volume Boost**: up to 2000 %, by swiping in from the right edge or shaking (off by default).

Everything is optional: each feature has its own switch in Frozio's settings (the Frozio button at the top of NaviMus's **Settings** tab), with export, import and reset.

## Requirements

| | |
|---|---|
| iOS | 17.0 or later |
| NaviMus | **1.6.2** (178), or 1.6.1 (173) |
| Server | any Subsonic-compatible server (Navidrome, Gonic, Airsonic…) |

Frozio checks the exact NaviMus build it was made for. On any other build it stays inactive and NaviMus runs as usual.

## Installation

Frozio is injected into a NaviMus IPA you provide; it does not ship NaviMus itself.

1. **Fork** this repository.
2. Get a **decrypted** NaviMus 1.6.2 IPA and either upload it as an asset to a draft release named `ipa-source` in your fork, or host it at a direct download URL.
3. Run **Actions → Build, inject, sign and release Frozio** (give `ipa_url` if you use a URL).
4. Download the IPA from the draft release **Frozio build _n_** in your fork.
5. Sign and install it with your own signer (Sideloadly, Feather, ESign, AltStore…).

<details>
<summary>Optional: let CI sign the IPA</summary>

Set all five repository secrets and the workflow signs the IPA for you:

| Secret | Content |
|---|---|
| `BUILD_CERTIFICATE_BASE64` | your Apple certificate as a base64 `.p12` |
| `P12_PASSWORD` | the `.p12` password |
| `PROVISIONING_PROFILE_BASE64` | a base64 `.mobileprovision` for the app (or a wildcard App ID) |
| `TEAM_ID` | your 10-character Team ID |
| `KEYCHAIN_PASSWORD` | any random string (temporary CI keychain) |

</details>

> A re-signed app normally can't use iCloud. Frozio keeps NaviMus's library on the phone so the re-signed app doesn't crash when you add a server.

## Building from source

Releases are built only by GitHub Actions, so every IPA comes from the same toolchain. For working on Frozio on a Mac:

```bash
scripts/setup_mac.sh     # checks Xcode, Theos, ldid, insert_dylib
make FROZIO_DEBUG=1      # builds Frozio.dylib as CI does
make -C Harness run      # Frozio's own UI in the Simulator
```

NaviMus is an arm64 device binary and doesn't run in the Simulator; the harness covers Frozio's settings and views. More in [`docs/`](docs): [features and changes](docs/FEATURES.md), [design decisions](docs/DECISIONS.md), [layout](docs/LAYOUT.md).

## Reporting a problem

Open an [issue](../../issues/new/choose) with your iOS version, the Frozio version (Frozio's settings → About) and the steps to see it. A screen recording helps a lot.

## Credits

Frozio stands on the work of others. Thank you:

- **[taurus](https://github.com/xFr0z3n/taurus)**: settings kit, lyrics sources, word-by-word lyrics (GPL-3.0)
- **[Retrine](https://github.com/oneulddu/Retrine)**: lyrics look, translation, Colours background (GPL-3.0)
- **[FrozenMusic](https://github.com/xFr0z3n/FrozenMusic)**: offline translator (GPL-3.0)
- **[Kawarp](https://github.com/better-lyrics/kawarp)** by Better Lyrics: the fluid background (MIT)
- **VolumeBoostYT** by vasirakcalgux: Volume Boost (MIT)
- **ichitaso**: the OLED keyboard approach (rewritten, no code copied)

Every borrowed file is listed with its origin in [`docs/LICENSES.md`](docs/LICENSES.md).

## License

Frozio is free software under the [GNU General Public License v3.0](LICENSE).

Frozio is an independent project and is not affiliated with or endorsed by the developer of NaviMus. NaviMus and all other trademarks belong to their owners.
