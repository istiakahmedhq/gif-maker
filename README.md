# GIF Maker

A free Mac app that turns videos into GIFs. It works offline, and your files never leave your Mac.

<p align="center">
  <a href="https://github.com/istiakahmedhq/gif-maker/releases/latest/download/GIF-Maker.dmg">
    <img src="https://img.shields.io/badge/Download%20for%20Mac-GIF--Maker.dmg-8B3DD9?style=for-the-badge&logo=apple&logoColor=white" alt="Download GIF Maker for Mac" height="56">
  </a>
</p>

<p align="center">
  <b><a href="https://github.com/istiakahmedhq/gif-maker/releases/latest/download/GIF-Maker.dmg">⬇️ Click here to download GIF Maker</a></b><br>
  Free · Works offline · macOS 14 (Sonoma) or newer · Apple Silicon and Intel Macs
</p>

## Features
- Drag and drop videos, or pick files or a whole folder. Convert many at once.
- Reads MP4, MOV, WEBM, AVI, MKV, M4V and more.
- Size: width and height, with Keep shape, Crop to fill or Stretch.
- Frames per second, trim start and end, quality level, and a max file size.
- Loop forever, play once, or play a set number of times.
- Save next to the video or in any folder. Old GIFs are never overwritten.
- Tells you when a new version is out (checks GitHub Releases when it opens).

## Install
1. [Download GIF-Maker.dmg](https://github.com/istiakahmedhq/gif-maker/releases/latest/download/GIF-Maker.dmg).
2. Open it and drag **GIF Maker** into **Applications**.
3. First open only: if macOS blocks it, go to **System Settings > Privacy & Security** and click **Open Anyway**.
   (The app isn't signed with a paid Apple Developer account, so macOS asks you to confirm once.)

## For the developer
| Task | Command |
|---|---|
| Build FFmpeg to bundle (once) | `scripts/build-ffmpeg.sh` |
| Build the app and install it here | `scripts/build-app.sh --install` |
| Make the installer DMG | `scripts/make-dmg.sh` |
| Publish a new version | `scripts/release.sh 1.2 "What changed"` |

Versions go 1.1, 1.2, 1.3 … then 2.0. `release.sh` sets the version, builds, makes the DMG, tags `v1.2`,
and creates the GitHub Release. Every installed copy sees the new release the next time it opens.

Code: `Source/` (Swift, SwiftUI). `Engine.swift` builds the FFmpeg commands, `Converter.swift` runs the batch,
`Updater.swift` checks for updates, `App.swift` is the window.

## Credits
GIFs are made with [FFmpeg](https://ffmpeg.org) (LGPL 2.1), bundled inside the app. Its license and source link
are in `GIF Maker.app/Contents/Resources/FFmpeg Licenses`.
