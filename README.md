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
modalities before submitting anything. GPT-6.3 Astra accepts audio, text and
images in the tested Codex CLI 0.179.0 catalog. GPT-6.2 Sol accepts only
text and images. Select GPT-6.3 Astra in Answers for voice questions.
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

To start with one key press, open **Клавиши**, select the call app and
enable **Начинать запись сразу**. Save and close Settings. Only record with
participants’ consent. The default keeps the first confirmation in the panel.

Press Option S to connect. The red timer indicates that recording has begun.
Press Option S again to stop and send the question. A second press before
the timer appears cancels startup without sending. Extra presses during
submission are ignored. Cancel discards unsent audio.
The limit is one minute. Hiding the panel keeps recording active only when
the red menu bar indicator is available. With no menu icon, hiding the
panel cancels recording. Switching Zoom protection also cancels recording.

## Sharing a monitor

1. In Zoom Workplace → Settings → Share Screen → Advanced, turn on
   **Use Mac System Picker for screen sharing**.
2. In LumaKey → Settings → **Показ**, enable automatic Zoom compatibility.
   Choose **Пока Zoom закрыт** to hide the menu icon while Zoom is running.
   Save. Option Z opens the panel, where the sliders button opens Settings.
   Reopening LumaKey from Applications also opens Settings.
3. Share the whole desktop. With an empty conversation, press Option Z.
   Verify on a receiving device that the panel is visible only to you.
   Repeat after updating an app or changing the source.
4. Quit Zoom to restore the default video mask and conditional icon. Ending
   a meeting or stopping a share leaves Zoom running.

If you prefer manual activation, leave automatic mode off and keep the icon
visible. Choose **Режим Zoom…** from LumaKey’s menu while Zoom is running.

Zoom compatibility disables the extra video mask for both LumaKey windows.
It relies on a legacy macOS window setting that some recorders ignore. Other
recorders or a different Zoom configuration may show your content. Tooltips,
system dialogs and other macOS controls can still appear.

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
