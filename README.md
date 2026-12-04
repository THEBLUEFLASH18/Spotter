# Spotter

A coding coach that sits on top of your editor. Spotter lights the edge of the screen when it is on and shows a small bar under the notch where you say what you want to practice, then walks you through it one step at a time.

Spotter is an early build. The step-by-step sessions are sample text for now; no AI model is connected yet.

## Install

1. Download the latest `Spotter-x.y.z.dmg` from [Releases](https://github.com/THEBLUEFLASH18/Spotter/releases/latest).
2. Open it and drag Spotter into Applications.
3. Open Spotter from Applications. It is not signed with an Apple Developer ID, so the first time macOS will refuse to open it: go to System Settings → Privacy & Security and choose **Open Anyway**.

Spotter lives in the menu bar and has no Dock icon. Requires macOS 14 or later.

## Use

- **Control-Option-S** shows or hides Spotter from anywhere.
- Type a goal and press **Return** to start.
- **←** and **→** move between steps. **Esc** cancels or closes.
- The menu bar icon opens **Settings…**, where you pick the Signal or Quiet style.

## Updates

Spotter checks GitHub for a newer release once a day and offers to install it. You can also choose **Check for Updates…** from the menu bar icon, or turn automatic checks off in Settings.

## Build from source

Needs Xcode 15 or later.

```bash
./scripts/bundle.sh && open dist/Spotter.app
```

`./scripts/make-dmg.sh` also packs the app into `dist/Spotter-<version>.dmg`.

## Publish a release

1. Raise the number in `VERSION`, then commit and push.
2. Run `./scripts/release.sh "What changed"`.

This builds the DMG, signs the update feed, and creates the GitHub release. Installed copies pick it up on their next check.

Releases are signed with a private key kept in the login Keychain of the Mac that publishes them. Updates can only be published from a Mac that has that key, so back it up: `.build/artifacts/sparkle/Sparkle/bin/generate_keys -x <file>` exports it, and `generate_keys -f <file>` imports it on another Mac. Never commit that file.

## Layout

- `Sources/Spotter/`: the app (SwiftUI and AppKit)
- `design/`: the design reference and tokens the interface was built from
- `scripts/`: build, DMG and release scripts
- `assets/AppIcon.png`: the app icon
