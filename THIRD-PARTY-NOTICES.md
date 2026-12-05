# Third-party notices

Spotter builds on the work of others. This file credits each project and says how Spotter uses it. A copy ships inside the app at `Contents/Resources/THIRD-PARTY-NOTICES.md`.

## Sparkle

- What: the framework that checks for and installs Spotter's updates.
- Source: https://github.com/sparkle-project/Sparkle
- Licence: MIT, with separately licensed components (including bsdiff/bspatch, BSD 2-clause) listed in Sparkle's own LICENSE file. The full text of that file ships inside the app at `Contents/Resources/Sparkle-LICENSE.txt`.
- How it is used: bundled inside the app as `Sparkle.framework`, unmodified.

## yt-dlp

- What: the tool Spotter uses to search YouTube and read video captions for "Show me a video".
- Source: https://github.com/yt-dlp/yt-dlp
- Licence: The Unlicense for the source code. The project's ready-made macOS program (`yt-dlp_macos`) includes other components and is distributed by its authors under GPLv3+; see https://github.com/yt-dlp/yt-dlp/blob/master/THIRD_PARTY_LICENSES.txt.
- How it is used: Spotter does not include or redistribute yt-dlp. If you choose "Download helper" in Settings, your Mac downloads the official program directly from the project's GitHub releases, Spotter checks it against the checksum the project publishes, and it is kept in `~/Library/Application Support/Spotter/bin`. Spotter runs it as a separate program and uses only its search results, chapter lists and captions. If Spotter has not downloaded its own copy, one you installed yourself (for example with Homebrew) is used.

## YouTube

- "Show me a video" plays videos with YouTube's own embedded player, or opens them on youtube.com. Videos belong to their creators. YouTube is a trademark of Google LLC. Spotter is not affiliated with or endorsed by YouTube or Google.

## Brave

- Spotter can open videos in the Brave browser when you have it installed, and links to Brave's download page when you don't. Brave is a trademark of Brave Software, Inc. Spotter is not affiliated with or endorsed by Brave, and uses no referral link.

## Better Comments

- Spotter can write practice-file comments using the tags of the Better Comments editor extension (https://github.com/aaron-bond/better-comments, MIT) when you have it installed. Spotter reads the extension's settings; it includes none of its code.

## Mascot artwork

- The cloud mascot and its animations are original artwork belonging to Spotter's author. They are not open-source material and are not covered by any of the licences above.

## Voice

- When the mascot reads steps aloud it uses the speech voices built into macOS. No third-party speech software is included.
