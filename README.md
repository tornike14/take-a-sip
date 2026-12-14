# Take a Sip

A free water reminder that lives in your Mac's menu bar. A cartoon water bottle wiggles when it's time to drink and drops down a small "Take a sip!" panel.

**Download:** [takeasip.pages.dev](https://takeasip.pages.dev)

![Take a Sip](site/og.jpg)

## What it does

- Reminds you every 20 to 90 minutes, 30 by default, with a sound you can turn off.
- Stays quiet while your Mac is locked, asleep or idle, and during quiet hours.
- Says good morning the first time you're back at your Mac after a night away.
- Counts your sips for the day, with Undo and a "last sip" timer.
- Once a day it checks for updates with an anonymous ping (a random install ID, the app version, the macOS version and the chip type). Turn it off in the ⋯ menu.

macOS 14 or later, Apple silicon and Intel.

## Build it

Needs Xcode 26 or later.

```bash
./build.sh            # builds build/Take a Sip.app
./build.sh --install  # also copies it to /Applications
./build.sh --dmg      # also makes site/download/TakeASip.dmg
```

With a Developer ID Application certificate in the keychain and a notarytool profile named `takeasip`, `--dmg` signs, notarizes and staples the app and the disk image. Without them the app gets an ad-hoc signature.

`"build/Take a Sip.app/Contents/MacOS/Sip" --self-test` runs the checks for the day, quiet-hours, timer and version rules.

## Layout

- `Sources/Sip/`: the app (SwiftUI and AppKit). The bottle is drawn in code in `BottleSticker.swift`.
- `icon/AppIcon.icon`: the app icon, built by `actool`.
- `site/`: the landing page, served by Cloudflare Pages.
- `functions/api/ping.js` and `db/schema.sql`: the daily ping, stored in Cloudflare D1.
- `functions/download/[file].js`: serves the DMG and counts each download (day and country only).
- `stats.sh`: how many people use it.
