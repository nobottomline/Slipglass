# LumaKey

LumaKey is a macOS menu bar assistant for questions you see on screen or hear on a call. Answers appear in a floating panel beside your work.

## On a Discord call

Someone posts a worksheet with four variants. Open the photo and press **⌥A**. LumaKey sends the front window to your model. Only need the first variant? Type `1` and press Return while the answer is still coming in.

If the problem continues on a second photo, keep the panel open and press **⌥A** again. **⌥Z** hides the panel and brings the conversation back.

## In a Zoom study session

You're taking an open-book quiz where AI assistance is allowed. Your camera is on, you're sharing your screen, and the file is open. Press **⌥A** for a written question.

For a spoken question, get everyone's permission first. Press **⌥S**, confirm if prompted, then press **⌥S** again to send. LumaKey transcribes up to a minute of audio from the selected Discord or Zoom desktop app. Escape cancels the recording.

Check [what other participants can see](docs/guide.md#sharing-a-monitor) before sharing. Some recorders show the panel.

## Check the answer

Click the book to open **Research** beside the quick answer. Ask it to check a calculation with Python, plot a function, or find the relevant page in your lecture notes. Click a citation to read the original.

## Run from source

You'll need macOS 15+, Swift 6.2+ with the macOS SDK, Node.js 22+ and npm.

```sh
./script/build_and_run.sh
```

In Settings, choose Codex CLI signed in with ChatGPT or enter an OpenAI-compatible API base URL, key and model. Grant Screen & System Audio Recording access, select your call app, then save and close Settings.

[User guide](docs/guide.md) · [Privacy](docs/guide.md#privacy) · [Testing](docs/testing.md) · [Design decisions](docs/decisions.md)
