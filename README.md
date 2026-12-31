# LumaKey

LumaKey lives in the macOS menu bar. Send it a screenshot or a question from a call, and the answer opens in a floating panel.

[Run from source](#run-from-source) · [User guide](docs/guide.md) · [Privacy](docs/guide.md#privacy) · [Testing](docs/testing.md) · [Design decisions](docs/decisions.md)

![Quick solves sin x = cos x while Research plots both curves and marks their intersections](docs/images/lumakey.png)

| Shortcut | What it does |
| --- | --- |
| <kbd>⌥ A</kbd> | Send the active window to your model |
| <kbd>⌥ S</kbd> | Record audio from Zoom or Discord |
| <kbd>⌥ Z</kbd> | Hide the panel or bring it back |

## Research

In the example above, **Quick** finds where sin x and cos x intersect. Click the book below the answer to open **Research** with the same question.

> Plot both curves and mark the crossings.

Move the pointer along either curve to read its coordinates. Research can also check calculations with Python.

To look up a formula in your lecture notes, choose a folder and ask where it appears. Click a citation to open the original page.

## Zoom

To capture a spoken question, press **⌥ S** and click **Start Recording** if prompted. When the question ends, press **⌥ S** again. LumaKey sends the clip to your provider for transcription, then answers in **Quick**.

**Esc** discards the recording. Unsent clips expire after one minute.

## Discord

A worksheet arrives as two photos. Open the first and press **⌥ A**. Leave the panel open, switch to the second photo and press **⌥ A** again. Quick reads both pages together.

Only need the first of four variants? Type `1` and press **Return**, even while Quick is answering.

## Run from source

You’ll need macOS 15 or later, Swift 6.2 or later with the macOS SDK, Node.js 22+ and npm.

```sh
./script/build_and_run.sh
```

1. In **Settings → Answers**, choose **Codex subscription** if you’ve signed in to Codex CLI with ChatGPT. For an **OpenAI-compatible API**, enter the base URL, key and model.
2. In **Overview**, allow **Screen & System Audio Recording**.
3. In **Shortcuts**, select the Zoom or Discord desktop app for call audio. Click **Save**.

[Setup guide](docs/guide.md#build-and-launch) · [Call audio and dictation](docs/guide.md#call-audio-and-dictation) · [Screen sharing](docs/guide.md#sharing-a-monitor)
