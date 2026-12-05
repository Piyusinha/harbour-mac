<div align="center">

<img src="Docs/images/app-icon-256.png" alt="Harbor app icon: a frosted glass dock with colourful app tiles floating on a blue harbour" width="128">

# Harbor: a smarter Dock for macOS

**A free and open-source macOS Dock replacement** with Liquid Glass, live widgets that open on hover,
a dock that shows the apps you actually use, a home for your AI coding agents
(**Claude Code** and **Codex**), and **voice typing with a little buddy who sits on your dock**.

[**⬇ Download Harbor for Mac**](https://github.com/Piyusinha/harbour-mac/releases/latest) · macOS 14+ · Apple silicon & Intel

![Harbor, a custom macOS dock: time and weather, music, CPU and Agents widgets next to Finder, Apps, Chrome, Terminal and other apps, with Downloads and Trash](Docs/images/dock.png)

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Universal](https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-555)
![Notarized](https://img.shields.io/badge/notarized-Apple-34C759?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI + AppKit](https://img.shields.io/badge/SwiftUI-AppKit-0A84FF)
![Tests](https://img.shields.io/badge/tests-503%20passing-34C759)
![On-device speech](https://img.shields.io/badge/dictation-on--device-FF3B30?logo=apple)
[![License: GPL v3](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)

</div>

> **New in 1.1** 🎙 **Dictation**: press **fn ⇧**, talk, and watch your words type themselves into any app,
> while **Mochi, Bolt, Ace or Rex** sits on your dock and listens. On-device, Hindi + English too.
> [See it below ↓](#dictation-with-a-dock-buddy)

---

## Why Harbor

The macOS Dock is a fixed list. Harbor works out what belongs in your dock from how you use your
Mac, keeps it tidy, and adds widgets and your coding agents to the same glass slab.

| | |
|---|---|
| 🧠 **Smart apps** | Your most-used apps from macOS's own usage history: no pinning needed. Finder, Apps, Downloads and Trash always stay. Apps you never open don't take space. |
| 🗂 **Live overflow stack** | A few extra open apps get icons; the rest go into one stack whose icon is a live pile of the apps inside. Click for an Apple-style fan. |
| 🪄 **Widgets that open on hover** | Time & weather, music, system stats, focus timer and more rest at icon size and spring open when you hover them. |
| 🤖 **AI coding agents** | Claude Code and Codex sessions as animated pixel characters. Approve commands, answer Claude's questions and see token usage and limits, right from the dock. |
| 🎙 **Dictation with a buddy** | Press fn ⇧ and talk: your words are typed into whatever app you're in, as you speak. A little character hops onto your dock to listen. 100% on-device. |
| 🎵 **Music from anywhere** | Spotify, Apple Music, YouTube Music, or music in Chrome and Safari: artwork, scrolling title, shuffle, seek. Click to jump to the playing tab. |
| 🪟 **Window previews** | Hover an app for live window thumbnails, Stage Manager included. |

---

## Download and install

1. Download **Harbor-1.1.0.dmg** from the [latest release](https://github.com/Piyusinha/harbour-mac/releases/latest).
2. Open it and drag **Harbor** to **Applications**.
3. Open Harbor. A short setup lets you pick a look, grant permissions and hide the macOS Dock.

<img src="Docs/images/install.png" alt="Harbor installer window: drag the Harbor app icon onto the Applications folder" width="520">

> Harbor is signed with a Developer ID and **notarized by Apple**, so it opens like any other
> downloaded Mac app.

**Quitting Harbor always brings the macOS Dock back** (right-click the dock → Quit Harbor), and a
watchdog restores it if Harbor ever crashes. Harbor can open at login (Settings → Behaviour).

---

## AI coding agents in your dock

Agents is an optional extension: add it from **Settings › Extensions › Discover**. Harbor watches
your **Claude Code** and **Codex** sessions through their official hooks. Click **Connect** once (Harbor adds its hooks next to yours and keeps a backup), then:

- **See every session at a glance.** Pixel characters hop while working, jump with a **!** when an
  agent needs you, and doze when nothing runs. Hover the tile for tokens and limits.
- **Approve or deny commands** without switching to the terminal, optionally with a note.
- **Answer Claude's questions** by clicking an option or typing your own answer.
- **Jump to the session's terminal** (Terminal, iTerm, Ghostty, VS Code, …) with one click.

<p>
<img src="Docs/images/agents-approve.png" alt="Agents panel: Codex wants to run npm run test, with Allow and Deny buttons" width="380">
<img src="Docs/images/agents-question.png" alt="Agents panel: Claude Code asks which styling approach to use, with options to click and other sessions below" width="380">
</p>

<img src="Docs/images/agents-tile.png" alt="Agents widget opened on hover: 2 need you, Claude 1.8M tokens with Opus 82%, Codex 5-hour 34% and weekly 62%" width="300">

If you don't answer within about 4 minutes, or Harbor isn't running, the agent simply asks in the
terminal as usual: Harbor never blocks your work. Usage comes from local files only (Claude Code
transcripts, Codex session logs): no account tokens, no network.

## Dictation with a dock buddy

**Talk instead of typing, anywhere on your Mac.** Press **fn ⇧**, say what you mean, and your words
type themselves into the app you're in: email, Slack, a search bar, a code comment.

<img src="Docs/images/dictation-buddies.png" alt="The four dictation buddies sitting on a glass dock, each with a hand cupped to an ear: Mochi the marshmallow, Bolt the robot, Ace in a red cap and shades, and Rex the dino" width="820">

Pick your buddy. When the mic goes live they hop up from behind the dock and sit on its edge, right
above a transparent recording tile with the level and a timer:

<img src="Docs/images/dictation-ace-moments.png" alt="Ace on the dock in four moments: listening with a hand to his ear, writing on a tiny notepad, a happy hop with sparkles when pasted, and scratching his head when the mic is off" width="820">

| | |
|---|---|
| ⚡ **Types as you speak** | Each phrase is typed into your app about a second behind your voice, letter by letter, with a soft typewriter click. Or paste everything when you stop. |
| 🤫 **Stops by itself** | Stay quiet for 5 seconds and it finishes and pastes. **Esc** cancels. Press **fn ⇧** again any time. |
| 🔒 **Nothing leaves your Mac** | Apple's on-device speech engine (`SpeechTranscriber` on macOS 26+, on-device `SFSpeechRecognizer` on 14 and 15). No account, no server, works offline. |
| 🇮🇳 **Hindi + English** | Hinglish in one breath, plus Marathi, Tamil, Telugu, Bengali, Gujarati, Kannada, Malayalam, Punjabi and Urdu. Each language downloads once. |
| 🎭 **Four buddies** | **Mochi** the marshmallow, **Bolt** the robot, **Ace** with cap and shades, **Rex** the dino, or none for just the tile. |
| ⌨️ **Your shortcut** | fn ⇧, Right ⌥, Right ⌘, ⌃ ⌥ or ⌥ Space. |

Turn it on in **Settings › Extensions › Discover › From Harbor › Dictation › Get**. Harbor asks for the
microphone the first time you talk; the shortcut uses the Accessibility access Harbor already has.
An auto-hiding dock stays visible while the mic is live, so it's never listening unseen.

---

## How the dock decides what to show

```
 Finder · Apps · kept apps · suggested apps · a few open apps · [stack] │ Downloads · Trash
```

| Section | What goes there |
|---|---|
| **Always** | Finder first, the Apps launcher, Downloads and Trash |
| **Kept** | Apps you chose with **Keep in Dock**, in every Space |
| **Suggested** | Your most-used apps (8 by default) from macOS's usage history plus your app switches, ordered by habit so they don't reshuffle |
| **Open apps** | A few other running apps (5 by default; the frontmost always), fewer on narrow screens |
| **Stack** | Every other open app, most recent on top |

Every preset (Everyday, Studio, Developer, Minimal, Focus, Listening) uses the same rules: presets
change the look and the widgets. Right-click an app for **Keep in Dock** / **Don't Suggest**;
right-click the dock to change counts, rows, position, widgets on hover, or the menu bar icon.

<p>
<img src="Docs/images/dock-light-smart-apps.png" alt="Harbor in light glass: Finder, Apps and suggested apps, the overflow stack, Downloads and Trash" width="560">
<img src="Docs/images/overflow-stack.png" alt="The overflow stack: a live pile of three running app icons" width="300">
</p>

---

## Features

**Dock**
- Liquid Glass on macOS 26+ (frosted fallback on older), Light, Dark, Clear and Tinted, any colour
  or the wallpaper's; icon size, Dock-style magnification, running indicators, badges, bounces.
- One row, or two rows with the widget row appearing on hover. Bottom, left or right edge.
- Hides in full-screen apps and steps aside in Mission Control. While it runs, the hidden macOS
  Dock moves to Harbor's edge so window animations (minimise, restore) meet Harbor's icons.
- Folders, file stacks (Downloads: fan, grid or list), a Trash that knows when it's full and opens
  Finder's Trash, minimised-window cards, drag and drop, right-click menus like the system Dock's.
- Global shortcuts (⌥⌘D show/hide, ⌥⇧⌘D edit), VoiceOver, Reduce Motion, Increase Contrast.

**Widgets** (rest at icon size, open on hover)
- **Time & Weather** in one icon · **Now Playing** music controller · analog, digital and world
  clocks · calendar · weather (Open-Meteo, no API key) · system stats · focus timer · Pinch the
  pixel crab · GIF tile · **Agents** and **Dictation** (optional, from Discover).

**Customisation**
- Dock Spaces, six presets, `.harborpreset` files, settings import/export, edit mode with a widget
  gallery, and a Settings window in the style of System Settings.

---

## Build from source

Requirements: macOS 14+ and Xcode 26+.

```bash
git clone https://github.com/Piyusinha/harbour-mac && cd harbour-mac
OPEN=1 scripts/build-app.sh                       # → dist/Harbor.app
INSTALL=1 OPEN=1 scripts/build-app.sh             # install to /Applications and launch
SIGN_IDENTITY="Apple Development: You (TEAMID)" OPEN=1 scripts/build-app.sh   # keeps permissions across rebuilds
swift test                                        # 503 unit tests

# Release: universal, Developer ID–signed app in a styled, signed DMG (optionally notarized)
SIGN_IDENTITY="Developer ID Application: You (TEAMID)" NOTARY_PROFILE=… scripts/make-dmg.sh
```

### Permissions

| Permission | What it's for |
|---|---|
| Accessibility | Window titles and lists, previews, minimise/close, full-screen detection, badges, "New Window" |
| Screen Recording | Window preview thumbnails |
| Automation (Finder, Music, Spotify, browsers) | Trash, Now Playing fallback, opening the playing browser tab |
| Calendars · Location | Calendar widget · Weather widget (or set a city) |
| Microphone · Speech Recognition | Dictation (speech recognition only on macOS 14 and 15) |

Music from any player (YouTube Music, browsers) uses the free
[`media-control`](https://github.com/ungive/media-control) tool: `brew install media-control`.

---

## Extensions

Harbor has a plug-in system for widgets and dock items ([Docs/EXTENSIONS.md](Docs/EXTENSIONS.md)):
**script** (any executable printing JSON or SwiftBar-style text), **web** (HTML/JS with a
`window.harbor` bridge) and **native** (`.bundle` built against `HarborSDK`) runtimes, a `harbor`
CLI to scaffold and live-reload them, hover cards and click-through panels, and crash containment.
New in 1.1: widgets an extension shows only for a while (`showTransientWidget`), views that sit on the
dock's edge above a tile (`makeTileTopper`, how the buddy works) and transparent widgets
(`.widgetBackgroundHidden()`). Examples are in [Examples/](Examples).

## Architecture

A Swift package with layered modules ([Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md)):
`HarborCore` (pure, tested domain: layout engine, smart apps, usage ranking, editor, presets),
`HarborPlatform` (macOS services), `HarborSDK`, `HarborDesign`, `HarborUI`, `HarborWidgets`,
`ClaudeStatusPlugin` (Agents), `HarborDictationPlugin` (Dictation) and `HarborApp`.

## Known limits

- With Stage Manager, a window in the side strip previews as its last snapshot.
- Maximised windows can extend under the dock: macOS lets no third-party app reserve screen space.
- macOS always shows its own Dock in Mission Control; Harbor steps aside there.
- Codex questions can only be answered in the terminal (Codex has no hook for them).

---

## License

Harbor is free software: you can redistribute it and/or modify it under the terms of the
[GNU General Public License v3.0](LICENSE). In short: you can use, study, change and share it,
and anything you distribute that's built on Harbor must also be open source under the GPL.
Code adapted from other projects keeps its notices: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
Dictation includes code adapted from [Speak](https://github.com/mugoosse/speak) by Maxime Goossens,
licensed under the [GNU AGPL v3.0](LICENSES/AGPL-3.0.txt); the GPL and AGPL allow the two to be
combined, and the AGPL's terms also apply to Harbor as distributed.

---

<div align="center">

**Keywords:** macOS dock replacement · custom dock for Mac · dock widgets · Liquid Glass dock ·
Claude Code menu bar alternative · Codex usage · AI agent approvals · voice typing for Mac ·
on-device dictation · Hindi dictation Mac · SwiftUI dock · open-source Mac app

</div>
