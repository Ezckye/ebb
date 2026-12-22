<img src="docs/icon.png" width="96" alt="">

# Ebb

A mixer that lives in your Mac's notch and mixes itself. Rank your apps once, and any app that makes a sound quiets the ones below it. When it stops, they come back.

- Hover over the notch to open the mixer. Drag apps to rank them, or set each volume by hand.
- Pings shorter than 0.4 seconds are ignored, and short pauses do not bring the music back early.
- Switch between speakers, headphones and displays, and set the output's volume, without leaving the notch.
- Already have an app in the notch? Turn on **Use the menu bar instead of the notch** in Settings.
- Right-click an app to leave it alone.
- No driver, no account, and no recording.

**[Download Ebb](https://github.com/Ezckye/ebb/releases/latest/download/Ebb.dmg)** · [See and hear it work](https://ebb.ezcky.dev/)

This is an early release. It needs macOS 26 or later and a Mac with Apple silicon. On a display without a notch, Ebb opens from the menu bar.

## Install

1. Open `Ebb.dmg` and drag Ebb to Applications.
2. Open Ebb. macOS will say it cannot check the app for malicious software. Click **Done**.
3. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**. Then confirm.

### Why macOS warns you

Apple checks, or notarizes, apps only for developers with a paid account. Ebb is free and does not have one, so macOS cannot tell you who made it. The warning does not mean that anything was found.

You do not have to take that on trust. The code is all here, and GitHub [builds each download](https://github.com/Ezckye/ebb/actions/workflows/release.yml) from it in public. You can also build Ebb yourself, below. Apple explains the warning in [Safely open apps on your Mac](https://support.apple.com/en-au/102445).

After an update, macOS may show the warning and ask for audio permission again.

## Build

Install Xcode 26 or later, then double-click `build.command`. The app appears in `dist`.

Run the tests of the mixing logic with `swift test`.

## Privacy

macOS asks for **System Audio Recording**, because hearing an app is the only way to adjust it. Ebb never uses the microphone, makes no network connections, and saves only your ranking, volumes and settings.

## How it works

Ebb opens a [Core Audio process tap](https://developer.apple.com/documentation/coreaudio/audiohardwarecreateprocesstap(_:_:)) for each app that plays, then plays the sound back at the right level. If Ebb quits, macOS removes the taps and your apps sound normal again.

Known limits:

- Tabs in one browser count as one app.
- Surround sound is mixed down to stereo while Ebb holds an app.
- Finding the app behind a helper process uses a macOS call that Apple does not document.

## Thanks

[AudioCap](https://github.com/insidegui/AudioCap) and [Fader](https://github.com/pantafive/fader) showed how process taps behave in practice.

## License

Copyright (C) 2026 Ezcky

Ebb is free software: you can redistribute it and modify it under the terms of the [GNU General Public License, version 3](LICENSE). It comes with no warranty.

The license covers the code. The Ebb name, the logo and app icon, and the website's two paintings, made from Ezcky's own photographs, are not included. All rights to them are reserved. If you distribute a modified version, please give it its own name, icon and artwork.

The italic typeface on the website, also used to draw the logo, is [Cormorant Garamond](https://github.com/CatharsisFonts/Cormorant), under the [SIL Open Font License](docs/cormorant-license.txt).
