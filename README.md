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

## Sharing a monitor

The default video mask can also hide LumaKey on your own Mac during a
Zoom share. For a whole-display presentation, try the following before
opening any sensitive material.

1. Open Zoom Workplace → Settings → Share Screen → Advanced. Turn on
   **Use Mac System Picker for screen sharing**.
2. Open LumaKey in the menu bar, choose **Режим Zoom…** and confirm.
   This item appears while Zoom Workplace is running. The panel and
   settings leave the screen. With an existing conversation, choose to
   keep it or explicitly clear it before testing. Keeping it means the
   next Option Z reveals that conversation and draft.
3. Share the entire desktop. With an empty conversation, press Option Z.
   Check that you see the panel and a participant sees the desktop behind
   it. Repeat after changing the source or restarting the share.
4. Turn **Режим Zoom** off after presenting. Quitting Zoom or LumaKey
   also resets it. Stopping a share or leaving a meeting does not.

This mode disables the extra video mask for both windows. It relies on
a legacy macOS window setting that some capture methods ignore. Another
recorder or a different Zoom configuration may show your content.
Menus, tooltips, system dialogs and the menu bar icon can still appear.
Option Z hides the answer locally. Close Settings separately.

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
- If visibility is uncertain, hide the panel before sharing or share only the
  specific application window you want others to see.

## Checks

`swift test` runs synthetic checks. `LUMA_CHECK_CODEX=1 swift test --filter syntheticVoice`
also sends synthetic speech using the local ChatGPT account and consumes quota.
`./script/build_and_run.sh --verify` opens a temporary app instance, checks math rendering,
sanitization and panel hiding, then exits. `--demo` opens an example without sending a question.

With Codex CLI installed, LumaKey closed and the default shortcuts free,
run `./script/verify_setup.sh` to check registration, conflict recovery,
permission routing, panel visibility and capture. The capture check composes
only windows owned by the QA process. It verifies that the actual panel and
settings can be captured with their mask removed, then checks live background
changes through the protected window. It does not start Zoom or Discord.
A second process checks that the test app holds all three shortcuts, including
during simulated menu tracking. Synthetic Carbon events check routing inside
the app.
To check physical input, press Option A with Settings open and confirm the
receipt, then press Option Z twice and verify the panel appears and disappears.
The allowed path uses a simulated capture failure. No screen content or audio
goes to a model.

See [design decisions](docs/decisions.md) for supported transports and limitations.
