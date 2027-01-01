<div align="center">

<img src="docs/images/icon.png" width="96" height="96" alt="Slipglass app icon">

# Slipglass

**An invisible AI overlay for macOS, hidden from screen sharing.**<br>
Ask about your screen, live call audio, or local notes in a floating panel that stays out of recordings and never steals keyboard focus.

[Download for macOS](https://github.com/nobottomline/Slipglass/releases/latest) · [User guide](docs/guide.md) · [Screen sharing](docs/guide.md#sharing-a-monitor) · [Privacy](docs/guide.md#privacy) · [Changelog](CHANGELOG.md)

<sub>macOS 15+ · Apple Silicon &amp; Intel · Apple Notarized · Auto-updates via Sparkle 2 · MIT</sub>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/slipglass.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/images/slipglass-light.png">
  <img alt="Slipglass invisible floating overlay on macOS with Quick on the left and Research on the right" src="docs/images/slipglass.png" width="900">
</picture>

</div>

## Invisible by design

Slipglass is built to stay visible only to you while you work, share your screen, or stay on a call.

- **Hidden from screen sharing and recordings:** Built-in capture protection excludes Slipglass windows from shared displays and video streams. For Zoom and browser sharing, enable **Sharing compatibility** in **Settings → Sharing** (**While Zoom is open** with Zoom’s *Use Mac System Picker for screen sharing*, or **Always** for browser sharing).
- **Never steals keyboard focus:** Floats above your apps as a non-activating panel, so your active window keeps focus and cursor state.
- **Zero menu bar footprint:** Hide the menu bar icon automatically while Zoom is running, or remove it permanently. Summon or dismiss the overlay at any moment with <kbd>⌥ Z</kbd>.

> Capture protection depends on the recorder and macOS version, and the pointer or area-selection outline can still appear on stream. Always check what others see from a second device before sharing sensitive screens. See [Screen sharing](docs/guide.md#sharing-a-monitor).

## Shortcuts

| Shortcut | What it does |
| --- | --- |
| <kbd>⌥ A</kbd> | Send the collected pages, or capture and send the active window if there are none |
| <kbd>⌥ ⇧ A</kbd> | Add the current window or photo to a multi-page collection without sending |
| <kbd>⌥ R</kbd> | Drag over any region of the screen to send it or add it to a collection |
| <kbd>⌥ S</kbd> | Record live call or system audio from any app or browser (tap to start/stop, or hold and release) |
| <kbd>⌥ Z</kbd> | Hide the invisible overlay or recall the conversation at any time, even mid-answer |

## Built for live calls, screens, and deep research

### Quick — screen and call audio on the spot

- **Single window or multi-page capture:** Press <kbd>⌥ A</kbd> for an immediate answer on the active window. For multi-part tasks, press <kbd>⌥ ⇧ A</kbd> across several pages, check the thumbnails, then press <kbd>⌥ A</kbd> once to send them in order without duplicating the last page.
- **Live call audio from any app:** Press <kbd>⌥ S</kbd> on Zoom, Discord, Teams, Telegram, Meet, or any browser tab to capture system audio (always excluding your microphone and Slipglass itself). Slipglass transcribes up to a minute of audio and answers right away; <kbd>Esc</kbd> discards the clip.
- **Steer mid-answer:** If a screenshot has four variants and you only need the first, type `1` and press <kbd>Return</kbd> while the answer is still streaming — Quick redirects immediately without waiting for the first reply to finish.

### Research — verification beside Quick

Click **Research** to open a second pane beside **Quick** carrying the same question, screenshots, and call transcripts:

- Run sandboxed **Python 3** or **Bash** locally to verify calculations.
- Plot interactive function graphs with hover coordinates, asymptotes, and zoom.
- Point Research at up to 12 folders of local PDFs, Markdown, or text notes (pre-indexed in the background on your Mac) and click any citation to inspect the original page in place.

## Install

Requires **macOS 15 Sequoia or later** (Universal binary for Apple Silicon and Intel Macs, signed with Developer ID and Apple Notarized).

1. Download `Slipglass-<version>.dmg` from [GitHub Releases](https://github.com/nobottomline/Slipglass/releases/latest) and drag **Slipglass** into **Applications**.
2. Open **Slipglass** and complete the two-step setup: grant **Screen & System Audio** and **Microphone** access, then pick **Codex subscription** (signed in to Codex CLI with ChatGPT) or an **OpenAI-compatible API** (OpenAI, OpenRouter, DeepSeek, or any custom HTTPS endpoint).
3. **One-click updates:** Slipglass checks GitHub Releases automatically via Sparkle 2 (verified with EdDSA) and installs updates in place from the menu bar (**Check for Updates…**) or **Settings → Overview**.

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/images/settings-light.png">
  <img alt="Slipglass Settings Overview showing permissions, model provider, capture mode, and automatic updates" src="docs/images/settings-dark.png" width="720">
</picture>

</div>

## Build from source

Requires macOS 15 or later, Swift 6.2 or later with the macOS SDK, Node.js 22+, and npm.

```sh
./script/build_and_run.sh
```

To package a signed, notarized Universal release (`.dmg` and Sparkle `appcast.xml`):

```sh
./script/release.sh --notary-profile <notarytool-keychain-profile>
```

[Setup guide](docs/guide.md#build-and-launch) · [Call audio and dictation](docs/guide.md#call-audio-and-dictation) · [Screen sharing](docs/guide.md#sharing-a-monitor) · [Testing](docs/testing.md) · [Design decisions](docs/decisions.md)

## License

MIT — see [LICENSE](LICENSE).
