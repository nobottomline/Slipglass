<div align="center">

<img src="docs/images/icon.png" width="88" height="88" alt="Slipglass">

# Slipglass

**A floating AI overlay for macOS.**<br>
Ask about your window, a few pages, or a live call without leaving the app you’re working in.

[Download](#install) · [User guide](docs/guide.md) · [Screen sharing](docs/guide.md#sharing-a-monitor) · [Privacy](docs/guide.md#privacy) · [Testing](docs/testing.md) · [Design decisions](docs/decisions.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/slipglass.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/images/slipglass-light.png">
  <img alt="Slipglass floating overlay on macOS with Quick on the left and Research on the right" src="docs/images/slipglass.png">
</picture>

</div>

## On a Zoom call

Your camera is on, you’re sharing your screen, and a question is open in front of you. Check what others can see before opening the panel.

- **Written question on screen:** press <kbd>⌥ A</kbd> to capture the active window and get an immediate answer in **Quick**.
- **Live Call listening:** press <kbd>⌥ L</kbd> to start continuous on-device speech recognition (English, Russian, and Ukrainian via Telegram’s TinyASR — no audio leaves your Mac while listening). When a question is asked, press <kbd>⌥ S</kbd> or click **Answer** on the compact floating bar for an immediate reply without stopping the session.
- **One-shot call clip:** when Live Call is off, press <kbd>⌥ S</kbd> to record call or system audio (excluding your microphone), then press <kbd>⌥ S</kbd> again to send, or hold and release. <kbd>Esc</kbd> discards the clip.

For whole-display Zoom setup, see [Screen sharing](docs/guide.md#sharing-a-monitor).

## On a Discord call

You’re on a Discord call or streaming your screen when a multi-part worksheet arrives as photos, or someone asks a question over voice.

- **Steer mid-answer:** open a photo with four variants and press <kbd>⌥ A</kbd>. Only need the first one? Type `1` and press <kbd>Return</kbd> while the answer is still streaming. Quick redirects on the fly without waiting for the first reply to finish.
- **Multi-page problems:** press <kbd>⌥ ⇧ A</kbd> on each photo, including the last. Check the thumbnails, then press <kbd>⌥ A</kbd> once. Quick sends the pages in order without capturing the last one twice. <kbd>Esc</kbd> cancels the collection.
- **Call audio and instant toggle:** press <kbd>⌥ S</kbd> for spoken questions from Discord, and <kbd>⌥ Z</kbd> anytime to hide or recall the overlay without losing your conversation.

## Go deeper with Research

When a quick answer needs verification, click **Research** to open it beside **Quick** with the same question and screenshots.

- Run sandboxed **Python** or **Bash** to check calculations.
- Plot interactive function graphs with hover coordinates and zoom.
- Point Research at up to 12 folders of local PDFs, Markdown, or text notes (pre-indexed in the background) and click any citation to open the original page.

## Screen sharing

Slipglass disables window sharing (`NSWindow.sharingType = .none`) by default so it stays visible on your own screen, and floats without stealing keyboard focus from the window behind it. What others see depends on the app and macOS version — check from another device before sharing sensitive content.

- **Zoom, Discord, and browsers:** in Zoom, turn on **Use Mac System Picker for screen sharing**. Full-screen sharing can still capture the panel on some macOS versions and capture engines.
- **Screen recorders:** macOS screen recording (<kbd>⌘⇧5</kbd>) or legacy recorders can still capture the panel depending on macOS version. **Settings → Sharing → Extra capture protection** (off by default) adds a protected video mask, though macOS can hide protected layers on your own screen during active screen sharing or recording. The pointer and area selection can still appear on stream.
- **Menu bar icon:** hide it while Zoom is open or turn it off completely. Open the overlay anytime with <kbd>⌥ Z</kbd>.

## Shortcuts

| Shortcut | What it does |
| --- | --- |
| <kbd>⌥ A</kbd> | Send the collected pages, or capture and send the active window if there are none |
| <kbd>⌥ ⇧ A</kbd> | Add the current page without sending it |
| <kbd>⌥ R</kbd> | Drag over part of the screen to send it or add it to a collection |
| <kbd>⌥ S</kbd> | When Live Call is running, answer the latest spoken question; otherwise record a one-shot call clip |
| <kbd>⌥ L</kbd> | Start or stop Live Call (continuous on-device transcription + floating bar) |
| <kbd>⌥ Z</kbd> | Hide the overlay or bring the conversation back, even mid-answer |

## Install

Requires **macOS 15 or later** (Apple Silicon and Intel).

1. Download the DMG from [Releases](https://github.com/nobottomline/Slipglass/releases/latest) and drag **Slipglass** into **Applications**.
2. Open **Slipglass**, allow **Screen & System Audio** and **Microphone**, and choose **Codex** (signed in with ChatGPT) or your own **OpenAI-compatible API**.

Slipglass checks for updates automatically and updates in one click from the menu bar or Settings.

## Build from source

Requires macOS 15 or later, Swift 6.2+, Node.js 22+, and npm.

```sh
./script/build_and_run.sh
```

[Setup guide](docs/guide.md#build-and-launch) · [Call audio and dictation](docs/guide.md#call-audio-and-dictation) · [Screen sharing](docs/guide.md#sharing-a-monitor) · [Testing](docs/testing.md) · [Changelog](CHANGELOG.md)

## License

MIT — see [LICENSE](LICENSE).
