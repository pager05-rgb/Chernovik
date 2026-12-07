# Chernovik

<img src="docs/icon.png" alt="Chernovik app icon" width="88" height="88">

**A sheet of scratch paper for your Mac.**

[Русская версия](README.ru.md) · [Installation](#install) · [Build from source](#build-from-source)

Open Chernovik and start typing. It keeps quick notes, ideas, and reference numbers in one chronological view. It runs offline, is free to use, and is open source under the MIT License.

| Light | Dark |
| :---: | :---: |
| ![Chernovik in light mode with fictional demonstration notes](docs/screenshots/en-light.png) | ![Chernovik in dark mode with fictional demonstration notes](docs/screenshots/en-dark.png) |

## What you can do

- **Write without leaving the keyboard.** Press Return to save a note or Shift–Return to start a new line. Your unfinished draft is saved as you type and restored next time.
- **Find a note by any fragment.** Search the full archive without matching case. Notes are grouped by day, with the newest on top.
- **Edit, copy, or undo a deletion.** Double-click a note to edit it. Select part of a note to copy it, or use the context menu for the whole note. Editing preserves the original date.
- **Keep it nearby.** Pin the window above other windows if you like. Chernovik follows the macOS appearance and language preferences, with English and Russian available.
- **Keep a copy.** Create or restore a SQLite backup, or export the archive as UTF‑8 text. Chernovik also makes a local automatic backup.

## Install

1. In this repository’s **Releases** tab, download `Chernovik-1.1.0-macos-universal.zip` and its `.sha256` file.
2. From the download folder, verify the checksum with `shasum -a 256 -c Chernovik-1.1.0-macos-universal.zip.sha256`.
3. Unzip the archive, move `Chernovik.app` to **Applications** or to `~/Applications`, and open it.

**Signing and Gatekeeper.** This ZIP is ad hoc signed, has no Apple notarization ticket, and failed Gatekeeper’s distribution assessment. macOS may block the downloaded app. If the alert says the developer cannot be verified or Apple cannot check the app, and you trust this release and have verified the checksum, macOS may offer **Open Anyway** under **System Settings → Privacy & Security** after the first launch attempt. If it offers no exception, build from the source below. If the alert says the app is damaged or will harm your computer, stop and investigate. [Apple’s guidance on opening apps safely](https://support.apple.com/en-us/102445)

**Verified compatibility** is macOS 27.2.1 on Apple Silicon, both natively (`arm64`) and with the `x86_64` slice running under Rosetta. The universal binary declares a minimum of macOS 14.0. Other macOS versions and physical Intel Macs have yet to be tested.

## Your notes stay on your Mac

Chernovik has no account, ads, telemetry, analytics, or network dependencies. It uses the system SQLite library. The archive is at `~/Library/Application Support/Chernovik/archive.sqlite3`; backups are in the adjoining `Backups` folder. To keep your data when updating, quit the app and replace only `Chernovik.app`.

## Build from source

Install Apple Command Line Tools for Xcode. Run these commands from a checkout of this repository.

```sh
./Scripts/build.sh
open build/Chernovik.app
```

The script builds a universal, locally signed app. Use `./Scripts/install.sh` to copy it to `~/Applications`. For a later build, pass a fresh output directory to the build script, quit Chernovik, then pass the new app path to the install script. Run `./Scripts/test.sh` from a graphical session for the SQLite and AppKit checks.

## License

Project source, documentation, and the custom paper icon are available under the [MIT License](LICENSE). Chernovik links to the Swift and macOS system libraries and uses AppKit and the system SQLite. The pin control uses a system SF Symbol. The release does not bundle third-party libraries or fonts. [SQLite copyright](https://www.sqlite.org/copyright.html) · [Apple SF Symbols](https://developer.apple.com/sf-symbols/)
