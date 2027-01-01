<div align="center">

# Slipglass

**Ask about a window, a few pages, or a question from a call.**<br>
Slipglass answers in a floating macOS panel while you keep working in the original app.

[Download](#install) · [User guide](docs/guide.md) · [Screen sharing](docs/guide.md#sharing-a-monitor) · [Privacy](docs/guide.md#privacy) · [Testing](docs/testing.md) · [Design decisions](docs/decisions.md)

![Slipglass floating overlay on macOS with Quick on the left and Research on the right](docs/images/slipglass.png)

</div>

| Shortcut | What it does |
| --- | --- |
| <kbd>⌥ A</kbd> | Send the collected pages, or capture and send the active window if there are none |
| <kbd>⌥ ⇧ A</kbd> | Add the current page without sending it |
| <kbd>⌥ R</kbd> | Drag over part of the screen to send it or add it to a collection |
| <kbd>⌥ S</kbd> | Record live call or system audio from any app or browser (tap to start/stop, or hold and release) |
| <kbd>⌥ Z</kbd> | Hide the overlay or bring the conversation back, even mid-answer |

## Install

Requires **macOS 15 Sequoia or later** (Universal binary for Apple Silicon and Intel Macs).

1. Download `Slipglass-<version>.dmg` from [GitHub Releases](https://github.com/nobottomline/Slipglass/releases/latest) and drag **Slipglass** into **Applications**.
2. Open **Slipglass** and complete the two-step setup: grant **Screen & System Audio** and **Microphone** access, then choose **Codex subscription** (signed in to Codex CLI with ChatGPT) or an **OpenAI-compatible API** (OpenAI, OpenRouter, DeepSeek, or any custom endpoint).
3. **One-click updates:** Slipglass checks GitHub Releases automatically via Sparkle 2 (verified with EdDSA) and can update in place from the menu bar (**Check for Updates…**) or **Settings → Overview**.

## Screen sharing

Slipglass floats over your work as a non-activating panel, so your active window keeps keyboard focus. Check the view from another device before sharing sensitive content.

- **Capture protection** depends on the recorder and macOS version. The pointer and area selection can appear in a recording.
- **Zoom and browser sharing:** turn on **Sharing compatibility** in **Settings → Sharing** (**While Zoom is open** with Zoom’s **Use Mac System Picker for screen sharing**, or **Always** for browser screen sharing).
- **Hidden menu bar icon:** remove the menu bar icon while Zoom is open or hide it permanently. Open the overlay anytime with <kbd>⌥ Z</kbd>.

## On a Zoom call

Your camera is on, you’re sharing your screen, and a question is open in front of you. Check what others can see before opening the panel.

- **Written question on screen:** press <kbd>⌥ A</kbd> to capture the active window and get an immediate answer in **Quick**.
- **Spoken question on the call:** press <kbd>⌥ S</kbd> to record call or system audio (excluding your microphone), then press <kbd>⌥ S</kbd> again to send, or hold and release. Slipglass transcribes up to a minute of audio and answers right away. <kbd>Esc</kbd> discards the clip.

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

## Build from source

You’ll need macOS 15 or later, Swift 6.2 or later with the macOS SDK, Node.js 22+, and npm.

```sh
./script/build_and_run.sh
```

To package a Universal signed release (`.dmg`, `.zip`, and Sparkle `appcast.xml`):

```sh
./script/release.sh --notary-profile <notarytool-keychain-profile>
```

[Setup guide](docs/guide.md#build-and-launch) · [Call audio and dictation](docs/guide.md#call-audio-and-dictation) · [Screen sharing](docs/guide.md#sharing-a-monitor) · [Testing](docs/testing.md) · [Changelog](CHANGELOG.md)

## License

MIT — see [LICENSE](LICENSE).
