# LumaKey

Ask about a window or a short excerpt of a call from the macOS menu bar.
The floating panel keeps the current conversation. Equations render with bundled KaTeX.

## Continue a conversation

Type below the answer and press Return or click the arrow. A follow-up never
captures the screen or records sound. You can also start with a typed question.
Scroll up to see earlier messages. Option Z hides the panel without losing
your draft. Use the pencil to clear the conversation. A new screenshot or
recording starts a separate conversation. Changing providers or credentials
also clears the current task.

The two icons below each completed answer apply to that answer only.
Copy puts the selected answer on the clipboard, including its original Markdown
and LaTeX. The circular arrows request another answer to the same question.
When there are multiple versions, use the arrows next to the counter to switch.
Each version keeps its own follow-ups. Cancelling a retry keeps the current
answer and draft.

## Try it

Use macOS 15 or later, a Swift 6.2+ toolchain with the macOS SDK, Node 22+ and npm.
Run `./script/build_and_run.sh`. The first build downloads pinned Swift and JavaScript dependencies.
The bundle is staged in `dist/LumaKey.app`. Signing is ad hoc by default. Set
`LUMA_SIGN_IDENTITY` to a local signing identity for stable permission grants across rebuilds.

Open Settings and grant Screen & System Audio Recording access. Relaunch LumaKey
if macOS requests it. With Settings open, press Option A to check the shortcut
without taking a screenshot. A checkmark on the Keys tab confirms delivery.
If registration fails, choose an alternative or free the shortcut and retry.
Save and focus the window you want to ask about.

Choose Codex or an HTTPS Chat Completions endpoint on the Answers tab. For Codex,
install the CLI and sign in with ChatGPT. LumaKey checks the account and input
modalities before submitting anything. The default model is GPT-6.3 Astra.
For an API endpoint, supply a base URL ending in the provider's API version
and a compatible model ID. API usage may be billed separately.

| Shortcut | Action |
| --- | --- |
| Option A | Send the front window, or the display under the pointer if explicitly selected |
| Option S | Start listening to Discord or Zoom. Press again to send |
| Option Z | Hide or recall the panel, including while an answer streams |

Shortcut assignments take effect immediately. With Settings visible, Option A
and Option S only test key delivery. Option Z always shows or hides the answer,
including a previous answer. Close Settings before asking a question. The menu
shows the last shortcut received during this session and the time it arrived.
If Option alone does not reach the app, try the Control–Option alternative
next to the recorder. Use Reconnect Shortcuts in the menu to retry registration.

During a recording, the menu bar icon turns red. Opening Settings brings back
the recording controls. Cancel discards unsent audio. Stop and Send submits it. Hiding the
panel leaves recording active. Unsent audio expires after one minute.

## Share the desktop in Zoom

If Zoom is already sharing the monitor, stop sharing before opening LumaKey.
Sharing a monitor directly can expose the answer panel even when a macOS
screenshot omits it.

1. On the display you want to present, open the LumaKey menu and choose
   **Открыть «Экран для показа»**. Confirm to start a local video preview.
2. In Zoom, share the individual window **Экран для показа**. Selecting the
   monitor or all LumaKey windows can expose answers. Keep the preview open
   behind your other windows.
3. Check the audience view with an empty panel. Switch apps and press
   Option Z to check the panel stays out of the presentation. Other apps,
   meeting controls and notifications may appear.
4. Stop sharing in Zoom, then choose **Закрыть окно показа** in LumaKey.
   Closing the window also stops local capture. Ending the Zoom meeting
   alone does not close the local preview.

The preview excludes LumaKey windows on the selected display. It sends no
video to the model and captures no sound. The screen and voice shortcuts
still send the question you request. If you need only one application,
share that application's window directly in Zoom.

## Privacy

- Get participants' consent before recording. Choose the desktop call app in Settings.
  All sounds from that app can be included. LumaKey does not request microphone input.
- A capture requires macOS Screen & System Audio Recording permission. Check the window
  before pressing the shortcut. A screen question sends an image immediately.
- The app keeps the current conversation, versions and original screenshot in memory.
  Codex normally reuses a temporary thread. A retry or a follow-up after switching
  versions can send the original screenshot again. Chat Completions sends earlier
  messages and the original screenshot
  to the same endpoint with each follow-up. Follow-ups never replay audio.
  DeepSeek uses its transcript. Without a transcript, a retry uses the first
  answer as context and may miss details of the spoken question. The selected provider and its CLI have their own data
  and retention policies. API keys live in Keychain. Settings and instructions stay in local
  preferences. Do not put secrets in instructions.
- A visible panel can appear in screenshots and screen recordings. For private answers,
  share a specific window and verify the audience view. Hide the panel before capturing a display.

## Checks

On an unlocked test desktop with screen recording access for the terminal,
run the following check. It captures a small area of a generated pattern behind
a second window, verifies the live output, and checks cancellation and cleanup.

```sh
mkdir -p .build
swiftc -D PRESENTATION_CHECK -swift-version 6 -target "$(uname -m)-apple-macos15.0" \
  Sources/LumaKey/Presentation.swift script/CheckPresentation.swift -o .build/testPresentation
.build/testPresentation
```

This check does not test Zoom's capture settings or the remote participant view.

`swift test` runs synthetic checks. `LUMA_CHECK_CODEX=1 swift test --filter syntheticVoice`
also sends synthetic speech using the local ChatGPT account and consumes quota.
`./script/build_and_run.sh --verify` opens a temporary app instance, checks math rendering,
sanitization and panel hiding, then exits. `--demo` opens an example without sending a question.

With Codex CLI installed, LumaKey closed and the default shortcuts free,
run `./script/verify_setup.sh` to check registration, conflict recovery,
permission routing and panel visibility.
A second process checks that the test app holds all three shortcuts, including
during simulated menu tracking. Synthetic Carbon events check routing inside
the app.
To check physical input, press Option A with Settings open and confirm the
receipt, then press Option Z twice and verify the panel appears and disappears.
The allowed path uses a simulated capture failure. No screen content or audio
goes to a model.

See [design decisions](docs/decisions.md) for supported transports and limitations.
