# Spotter

![Spotter, a coding coach for macOS, with Terminal Spotter holding an ASCII dumbbell](assets/marketing/spotter-terminal-readme-hero.png)

A coding coach that sits on top of your editor. Spotter lights the edge of the screen while you are in your editor, a terminal or Spotter itself and shows a small bar under the notch where you say what you want to practice, then walks you through it one step at a time.

Spotter is an early build. Add your own Claude or ChatGPT API key in Settings to get real coaching steps; without one it shows sample steps.

## Install

1. Download the latest `Spotter-x.y.z.dmg` from [Releases](https://github.com/THEBLUEFLASH18/Spotter/releases/latest).
2. Open it and drag Spotter into Applications.
3. Open Spotter from Applications. It is not signed with an Apple Developer ID, so the first time macOS will refuse to open it: go to System Settings → Privacy & Security and choose **Open Anyway**.

Spotter shows in the Dock and the menu bar. Requires macOS 14 or later.

## Use

- **Control-Option-S** shows or hides Spotter from anywhere.
- Type a goal and press **Return** to start.
- **←** and **→** move between steps. **Esc** cancels or closes.
- While a step is showing, these work even when your editor is in front: **Control-Option-N** next, **Control-Option-B** back, **Control-Option-P** look at the screen again.
- **Settings…** (in the Spotter menu or the menu bar icon) is where you pick the style, the AI, your editor, and whether Spotter may see your screen.

## AI coach

In **Settings…**, choose Claude or ChatGPT, pick a model, and paste your own API key. Spotter then asks that service to plan the steps for each goal you type. Without a key it shows sample steps.

- The key is stored only in the macOS Keychain on your Mac.
- The goal you type and the name of your editor are sent to the provider. Your screen is sent only if you turn on pointing (below).
- Usage is billed to your own Anthropic or OpenAI account.
- The first time a newly signed build reads the key, macOS asks once (choose **Always Allow**).

## Picking up where you left off

Spotter saves your session as you go. If you quit, the app crashes, or you leave a session part-way with Escape, the next time the bar is at its prompt it offers **Pick up where you left off**, with the goal and the step you were on. **Resume** (or Return on an empty field) puts you back on that step; **Start fresh** forgets it. A session you finished is not offered again, and neither is one older than 30 days.

The saved session holds your goal and the steps, in `~/Library/Application Support/Spotter/session.json`. It never contains your API key.

## Learning modes

Under the goal field, choose how much Spotter should teach. Each mode has its own colour.

- **Learn** (yellow): new to you. Spotter explains what the thing is, what the word means and each piece of syntax, one at a time, before any exercise.
- **Rebuild** (red-orange): you knew it once. A short recap, then exercises from easy to hard.
- **Practice** (green-blue): you know it. Exercises with little explanation.

Command-1, 2 and 3 pick a mode from the keyboard.

## Checking your work

When you press Next on a step that asks for code, the AI reads your saved practice file (and your screen, if pointing is on) and says whether the step is done. If it isn't, it says what to look at without giving the answer; press Next again to move on regardless. Save your file first: the AI only sees what is saved. Turn this off in Settings with **Check my work before moving on**.

## The mascot

Spotter's mascot, Terminal Spotter, lives in its own small see-through window, in the bottom-right corner to begin with. It idles and blinks while it waits, curls its dumbbell while Spotter thinks or checks your work, celebrates when a step is right, and does a victory hop when you finish a session.

- It reads each step, and what the check said, aloud. Click the mascot to stop it, or to hear the step again.
- **Natural voice:** in Settings under **Mascot**, choose **Download natural voice** for a smooth, human-sounding voice (about 175 MB, one download, free). It is computer-generated and runs entirely on your Mac. It needs an Apple silicon Mac with macOS 15 or later; other Macs use the Mac's own voice.
- Turn the mascot or its voice off, or change its size, in Settings under **Mascot**.

## Videos

Turn on **Offer videos for steps** in Settings and each step gets a **Show me a video** link. Spotter searches YouTube, and the AI picks a video and the moment in it that explains the step.

- Videos play in a small Spotter window that stays on top of your code and can be moved and resized. Settings can open them in Brave or your default browser instead.
- It needs a free open-source helper, [yt-dlp](https://github.com/yt-dlp/yt-dlp). Choose **Download helper** in Settings and your Mac fetches it from the project's GitHub releases (about 35 MB), Spotter checks it against the published checksum, and keeps it in `~/Library/Application Support/Spotter/bin`. A copy installed with Homebrew works too.
- What leaves your Mac for this: a search phrase goes to YouTube; video titles, chapters and captions go to the AI you chose; and the player loads from YouTube. Spotter never signs in and never downloads videos.
- This reads YouTube the way a browser does, not through an official YouTube service, so it can stop working when YouTube changes things.

## Moving things around

Drag the bar by its background to put it anywhere, and drag its right edge to make it wider or narrower. The mascot and the video window can be dragged and, for the video, resized. **Reset Window Positions** in the Spotter menu puts everything back.

## Pointing at things

Turn on **Point at things on my screen** in Settings and Spotter will draw a highlight box around what to click or where to type for each step: a button, a file, or the whole line of code. Under the switch you can add an arrow to the box and pick its colour: **Match the mode** (yellow for Learn, red-orange for Rebuild, green-blue for Practice) or one fixed colour.

- The glow and the highlight box show only while you are in Spotter, a code editor or a terminal. They fade out over a browser or any other app and come back when you return; the bar stays where it is. While they are hidden Spotter does not take a screenshot for pointing either; it looks once you are back. Until Spotter knows your editor (it notices it when you open it, or you pick it in Settings) they stay on over every app, and it can look there too. To keep them on over every app, turn off **Show the glow and highlights only over Spotter and my editor** under the Editor picker in Settings.
- It is not only for code. Ask how to do something in your editor, such as "show me how to add and delete files in VS Code" or "where are the settings", and Spotter walks you through it one click per step, boxing each button, menu or setting in turn.
- It works by taking a screenshot (without Spotter's own windows) when a session starts and at each step, and sending it to the AI you chose. It is off until you turn it on, and nothing is captured while it is off.
- macOS asks for the Screen & System Audio Recording permission. After allowing it, quit and reopen Spotter.
- The AI decides where to point, so it can be wrong, especially for small targets.
- Steps that only explain an idea have nothing on screen to find, so Spotter takes no screenshot for them. **Look anyway** in the bar overrides that.
- **Use a lighter model for pointing** in Settings makes pointing far cheaper by using the provider's lightest model for it. Its boxes may be less exact on small buttons. Your chosen model still plans the steps and checks your work.

## What it costs

Settings shows **Tokens used since Spotter opened**, counted as your provider reports them and split into planning, pointing, checking and videos. Each call is also added as one line to `~/Library/Application Support/Spotter/usage.csv`. Only the time, the kind of call, the model and the token counts are kept: never your goal, code, screen or key. Screenshots are the largest part of a session, so pointing and checking cost the most.

## Starting from nothing

If you ask to learn something and have no code for it yet, Spotter writes a small practice file with TODOs and offers to create it. You choose one main practice folder: make a folder wherever you like, right-click it in Finder, hold Option and choose “Copy … as Pathname”, and paste the path into Spotter (it asks the first time, and the setting is in Settings under “Practice folder”). Each practice item becomes a subfolder of it. Files open in your editor, or are shown in Finder when Spotter can't find an editor. Spotter opens your main practice folder in the editor each time, so you only need to tell the editor to trust it once. If a practice file shows without comment colours or other extensions, the editor opened the folder in Restricted Mode: click “Restricted Mode” at its bottom-left and choose Trust. Each step also comes with a one-line explanation of the idea behind it.

If you use the Better Comments extension in VS Code, Cursor or Windsurf, Spotter writes the practice file's comments with its tags so they show in colour: `!` for a warning, `?` for a question to think about, `TODO` for code you need to write, `*` for a key idea. It uses your own tags if you have customised them.

## Updates

Spotter checks GitHub for a newer release once a day and offers to install it. You can also choose **Check for Updates…** from the menu bar icon, or turn automatic checks off in Settings.

## Build from source

Needs Xcode 16 or later.

```bash
./scripts/bundle.sh && open dist/Spotter.app
```

`./scripts/make-dmg.sh` also packs the app into `dist/Spotter-<version>.dmg`.

## Publish a release

1. Raise the number in `VERSION`, then commit and push.
2. Run `./scripts/release.sh "What changed"`.

This builds the DMG, signs the update feed, and creates the GitHub release. Installed copies pick it up on their next check.

Releases are signed with a private key kept in the login Keychain of the Mac that publishes them. Updates can only be published from a Mac that has that key, so back it up: `.build/artifacts/sparkle/Sparkle/bin/generate_keys -x <file>` exports it, and `generate_keys -f <file>` imports it on another Mac. Never commit that file.

## Signing

Builds are signed with a self-signed certificate named `Spotter Signing`, kept in the login Keychain of the Mac that builds them. It gives every build the same identity, so macOS keeps Spotter's Keychain and Screen Recording approvals across rebuilds and updates. Without it the build script falls back to an ad-hoc signature and macOS asks again after every build.

It is not an Apple Developer ID: other Macs still show the "Open Anyway" warning on first launch. If the certificate is ever lost, create a new one with the same name; macOS will ask for the approvals once more and then remember them again.

## Layout

- `Sources/Spotter/`: the app (SwiftUI and AppKit)
- `design/`: the design reference and tokens the interface was built from
- `scripts/`: build, DMG and release scripts
- `assets/AppIcon.png`: the app icon
- `assets/Mascot/`: the mascot's animation frames, made by `scripts/make-mascot-frames.py` from the clips in `assets/MascotSource/` (the clips are not put in the app)
- `THIRD-PARTY-NOTICES.md`: credits for the open-source projects Spotter builds on
