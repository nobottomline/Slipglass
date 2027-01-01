<div align="center">

# LumaKey

**Ask about a window, a few pages, or a question from a call.**<br>
LumaKey answers in a floating macOS panel while you keep working in the original app.

[Run from source](#run-from-source) · [User guide](docs/guide.md) · [Screen sharing](docs/guide.md#sharing-a-monitor) · [Privacy](docs/guide.md#privacy) · [Testing](docs/testing.md) · [Design decisions](docs/decisions.md)

![LumaKey floating overlay on macOS with Quick on the left and Research on the right](docs/images/lumakey.png)

</div>

| Shortcut | What it does |
| --- | --- |
| <kbd>⌥ A</kbd> | Send the collected pages, or capture and send the active window if there are none |
| <kbd>⌥ ⇧ A</kbd> | Add the current page without sending it |
| <kbd>⌥ R</kbd> | Drag over part of the screen to send it or add it to a collection |
| <kbd>⌥ S</kbd> | Record live call audio from Zoom or Discord (tap to start/stop, or hold and release) |
| <kbd>⌥ Z</kbd> | Hide the overlay or bring the conversation back, even mid-answer |

## Screen sharing

LumaKey floats over your work as a non-activating panel, so your active window keeps keyboard focus. Check the view from another device before sharing sensitive content.

- **Capture protection** depends on the recorder and macOS version. The pointer and area selection can appear in a recording.
- **Zoom and browser sharing:** turn on **Sharing compatibility** in **Settings → Sharing** (**While Zoom is open** with Zoom’s **Use Mac System Picker for screen sharing**, or **Always** for browser screen sharing).
- **Hidden menu bar icon:** remove the menu bar icon while Zoom is open or hide it permanently. Open the overlay anytime with <kbd>⌥ Z</kbd>.

## On a Zoom call

Your camera is on, you’re sharing your screen, and a question is open in front of you. Check what others can see before opening the panel.

- **Written question on screen:** press <kbd>⌥ A</kbd> to capture the active window and get an immediate answer in **Quick**.
- **Spoken question on the call:** press <kbd>⌥ S</kbd> to record audio directly from the Zoom desktop app (excluding your microphone), then press <kbd>⌥ S</kbd> again to send, or hold and release. LumaKey transcribes up to a minute of audio and answers right away. Turn on **Start recording immediately** in Settings to skip the first-time confirmation. <kbd>Esc</kbd> discards the clip.

For whole-display Zoom setup, see [Screen sharing](docs/guide.md#sharing-a-monitor).

## On a Discord call

You’re on a Discord call or streaming your screen when a multi-part worksheet arrives as photos, or someone asks a question over voice.

- **Steer mid-answer:** open a photo with four variants and press <kbd>⌥ A</kbd>. Only need the first one? Type `1` and press <kbd>Return</kbd> while the answer is still streaming. Quick redirects on the fly without waiting for the first reply to finish.
- **Multi-page problems:** press <kbd>⌥ ⇧ A</kbd> on each photo, including the last. Check the thumbnails, then press <kbd>⌥ A</kbd> once. Quick sends the pages in order without capturing the last one twice. <kbd>Esc</kbd> cancels the collection.
- **Call audio and instant toggle:** press <kbd>⌥ S</kbd> for spoken questions from Discord, and <kbd>⌥ Z</kbd> anytime to hide or recall the overlay without losing your conversation.

## Go deeper with Research

When a quick answer needs verification, click the book icon below it to open **Research** beside **Quick** with the same question and screenshots.

- Run sandboxed **Python** or **Bash** to check calculations.
- Plot interactive function graphs with hover coordinates and zoom.
- Point Research at a folder of local PDFs, Markdown, or text notes and click any citation to open the original page.

## Run from source

You’ll need macOS 15 or later, Swift 6.2 or later with the macOS SDK, Node.js 22+, and npm.

```sh
./script/build_and_run.sh
```

1. In **Settings → Answers**, choose **Codex subscription** (signed in to Codex CLI with ChatGPT) or an **OpenAI-compatible API** with your base URL, key, and model (including OpenRouter and DeepSeek).
2. In **Settings → Overview**, allow **Screen & System Audio Recording**.
3. In **Settings → Shortcuts**, select **Zoom** or **Discord** for call audio.
4. In **Settings → Sharing**, set your **Sharing compatibility** and **Menu bar icon** preferences, then click **Save**.

[Setup guide](docs/guide.md#build-and-launch) · [Call audio and dictation](docs/guide.md#call-audio-and-dictation) · [Screen sharing](docs/guide.md#sharing-a-monitor) · [Testing](docs/testing.md)
