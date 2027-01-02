# Using Slipglass

[Back to Slipglass](../README.md) · [Testing](testing.md) · [Design decisions](decisions.md)

[Build](#build-and-launch) · [Quick](#quick) · [Research](#research) · [Web search](#reasoning-and-web-search) · [Shortcuts](#shortcuts) · [Audio](#call-audio-and-dictation) · [Screen sharing](#sharing-a-monitor) · [Privacy](#privacy)

## Build and launch

Use macOS 15 or later, the macOS SDK, Swift 6.2 or later, Node.js 22+ and npm.
The pinned KeyboardShortcuts package requires Swift 6.2.
Run `./script/build_and_run.sh` from the project root. The first build downloads
pinned dependencies and launches `dist/Slipglass.app`. It automatically signs
with an available Apple Development identity when present (falling back to an
ad hoc signature otherwise) so macOS keeps Screen Recording and Microphone
grants across rebuilds. Set `SLIPGLASS_SIGN_IDENTITY` to choose a specific identity
or `-` for ad hoc signing.

On first launch, Slipglass opens a brief two-step setup to grant **Screen & System Audio**
and **Microphone** access upfront and confirm your provider. If macOS asks you to
**Quit & Reopen** after enabling Screen & System Audio Recording, Slipglass automatically
reopens right where you left off. With Settings open, press Option A to check the shortcut
without taking a screenshot. A checkmark on the Shortcuts tab confirms delivery.
If registration fails, choose an alternative or free the shortcut and retry.
Save and focus the window you want to ask about. In Telegram for Mac,
wait for the photo to finish opening before you capture it. When Slipglass
recognizes the full-screen viewer, it targets the photo window and keeps
the panel above it. If the viewer size is ambiguous, try again once it settles.

Choose Codex or an HTTPS Chat Completions endpoint on the Answers tab. For Codex,
install the CLI and sign in with ChatGPT. Slipglass looks for `codex` in
`/opt/homebrew/bin`, `/usr/local/bin` and `~/.local/bin`. Slipglass checks the account and input
modalities before submitting anything. GPT-6.3 Astra accepts audio, text and
images in the tested Codex CLI 0.179.0 catalog. GPT-6.2 Sol accepts only
text and images. Select GPT-6.3 Astra in Answers for voice questions.
For **Your own API**, enter the HTTPS base URL, key and model ID. Omit
`/chat/completions` from the base URL. Choose a vision model for images and
scanned pages. Native web search is available through Codex only. API requests
may be billed separately.

## Quick

Type below the answer and press Return or click the arrow. A follow-up never
captures the screen or records sound. You can also start with a typed question.
Scroll up to see earlier messages. Option Z hides the panel without losing
your draft. Start a new chat from the title bar for a separate task.
Changing the provider, credentials or instructions clears both panes.

To add pictures without sending them yet, click the input field in Quick
or Research and press **Command V**. Paste a screenshot or copy image files
in Finder. Add a caption and press Return. Plain
text still pastes into the field.

**Collect first.** Press Option Shift A on each photo. Switch photos as usual
between presses. Quick keeps the pages in memory and shows thumbnails in order.
Remove any unwanted page with its ×, add a question if needed, then press
Option A once. It waits for pending captures and sends the set without taking
another picture. If a page fails, retry it or click Send to use the pages shown.
Option Z hides Quick without losing the collection. Escape, Cancel or opening
Settings discards it.

**Select an area.** Press Option R on the display under the pointer. Drag a
rectangle and release to send just that area. During collection the crop joins
the other pages instead. Escape or right-click cancels the selection and keeps
any collected pages. The outline and pointer may be visible to other people
during screen sharing. A selection cannot span displays.

**Send as you go.** To get an answer for each page, keep the panel open, switch to the next
photo and press Option A again. Quick keeps earlier answers and adds the
next page. If it is still answering a screenshot, it cancels that reply and
solves the unfinished pages together. Capturing with the panel hidden starts
a fresh task. Each conversation accepts up to eight images totaling 24 MB.

While Quick is answering, type a clarification and press Return. For example,
send just `1` to select the first variant on a screenshot. The square still
stops the reply. Codex can change direction in the current turn. If that
turn has ended or cannot accept input, Slipglass retries with the clarification
and the original images. Chat Completions always restarts the request, which
may incur an additional charge.

Both panels draw function graphs from a structured `plot` block. Ask for
a graph along with the solution. Dashed lines mark asymptotes and hollow
dots mark excluded points. Move the pointer along a curve to read approximate
coordinates. Use **+** and **−** to zoom, drag to move the view and choose
**Reset** to return to the original range. The graph uses local samples
of the model's expressions.

During a reply, scroll up to keep your place. Return to the bottom to
follow new text. Stop returns unfinished screenshots to the composer.
Remove an individual thumbnail with its × or add a caption and send again.

Under a question, Copy puts its text and original images on the clipboard.
Click the pencil to move the question and its images into the composer.
Editing removes the question and everything after it.

The controls below an answer apply to that answer only.
Copy puts the selected answer on the clipboard, including its original Markdown
and LaTeX. The circular arrows request another answer to the same question.
When there are multiple versions, use the arrows next to the counter to switch.
Each version keeps its own follow-ups. Cancelling a retry keeps the current
answer and draft.

## Research

Click the book in the title bar while Quick is answering, or the book below
a specific answer. Research opens beside Quick. Click **Start** to check the
task independently, or add instructions and press Return. With an empty chat,
you can ask Research directly. Codex uses High or your chosen Extra High or
Max. The custom API uses the same model as Quick and requires tool calling.

While Research is answering, type a clarification and press Return or click
the arrow. Shift-Return adds a line. The square stops the answer. Corrections
stay with the question when you edit, copy or regenerate it.

Codex steers the active turn, including work with course tools. If the CLI
cannot accept the clarification, Research restarts from the visible conversation
and attachments. For Chat Completions, a clarification replaces the outstanding
request and keeps completed tool results. A running command can finish first.
Remaining calls from the previous plan are skipped.
Replacement requests may incur additional charges.

Use the paperclip to select several images, or add individual PDFs, Markdown
and text documents before the first question instead of choosing a folder.
The image picker accepts PNG, JPEG and HEIC. Images are sent with the question.
The microphone adds a transcript to the Research draft for review. Escape
discards an unsent recording. Option A and Option S always target Quick.

To reuse courses or reference folders, open **Settings → Research → Add Folder…** and save.
You can add multiple folders at once (up to 12). Slipglass pre-indexes added folders in the
background on this Mac at launch and watches them for file changes, so each new Research chat
opens ready without re-indexing every time. Remove a folder in Settings to forget the default,
or add and remove individual folders right inside Research before sending your first question.
If one saved folder becomes unavailable while others are intact, Research warns on that folder
and keeps working with the remaining folders. Changing defaults leaves existing conversations intact.

Click **Add Folder…** in Research for a one-time selection. The macOS file picker
can appear on a shared screen. Slipglass builds an in-memory index on this Mac
from PDFs, Markdown and text files across all selected folders and their subfolders,
deduplicating overlapping files automatically. Once you submit,
the model can search across all folders together, request file names, excerpts, text sections,
page previews and full page images. **Settings → Answers → Web search** also applies when folders
are open. With search on, Codex can compare your material with
public sources. Search queries can include details from your files.

Research can run Bash scripts and Python 3 with or without folders. For
example, ask it to cross-reference values across several folders, verify a calculation using Python
and cite both the lecture and a public reference. Bash works in a temporary directory on
this Mac. It can read extracted text across all folders (`../course/D1.txt`, `D2.txt`, … and
`../course/manifest.json` mapping IDs to folders and paths), write scratch files and send
command results to the selected provider. It has no direct network access. Codex searches
the web separately. Stop discards the working directory. Each command has
20 seconds and 24 KB of output.

Python requires a local Python 3 runtime. Slipglass checks Command Line Tools,
Xcode, then standard framework and Homebrew locations. Third-party Python
packages may be unavailable. Quick chat never runs commands.

For large collections, choose the folders that cover the task. Each combined
index holds up to 240 documents and 6,000 pages (up to 256 MB total). Slipglass runs text recognition
on the first 32 scanned pages per folder. Research can still open a later
page as an image if you give it the document name and page number.

Click the step count to see what the agent did. Click a numbered reference
or a file under the answer to check the page in place. For text files, page
numbers refer to sections of up to 4,500 characters.

Research starts with the selected Quick conversation, including the original
images and any call transcripts. An unfinished Quick answer is excluded. Both
panes then proceed independently. To include later pages, open Research from
the latest Quick answer. This replaces the previous Research conversation.
Copy, retry, version switching and editing work within each pane. Option Z
hides both panes together. Closing Research discards its chat while keeping
pre-indexed default folders warm in memory for the next session.

## Reasoning and web search

Under **Settings → Answers → Codex subscription**, choose **Reasoning**.
Low keeps answers fast. Try High for a difficult question. The list comes from
the installed Codex CLI. On the tested Astra account it includes Low, Medium,
High, Extra High and Max. Save to apply it to the next question or retry.
The current chat and draft stay in place.

Turn on **Web search** to let Codex look up public facts when needed. You can
also ask explicitly for a search. A search indicator appears when Codex reports
a web lookup. Click an HTTPS citation to open it in your default browser.

Web search is off by default. Search queries can disclose information from the
conversation to search providers.
Switching it starts a fresh Codex thread on the next question using the visible
conversation and any retained screenshot. Previous audio is never replayed.
Dictation stays on Low with search off. Custom API settings are independent.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| Option A | Send collected pages, otherwise capture and send the front window or selected display |
| Option Shift A | Add a page without sending |
| Option R | Select an area to send or add to the collection |
| Option S | Answer the latest Live Call question when Live Call is running; otherwise tap to start/stop or hold to record a one-shot call clip |
| Option L | Start or stop Live Call (continuous on-device speech recognition and floating bar) |
| Option Z | Hide or recall the panel, including while an answer streams |

Shortcut assignments take effect immediately. With Settings visible,
capture and call shortcuts only test key delivery. Option Z always shows or hides the answer,
including a previous answer. Close Settings before asking a question.
If Option alone does not reach the app, try the Control–Option alternative
next to the recorder, or click **Retry** in **Settings → Shortcuts** when a shortcut is unavailable.

## Call audio and dictation

By default, **Settings → Sharing → Call audio from** is set to **All system audio**,
which records calls and audio from any desktop app or browser (Zoom, Discord,
Telegram, Microsoft Teams, Slack, Safari, Chrome, Arc, Google Meet, lectures, and more).
If you prefer to capture only one specific app, select any open application from
that menu and click **Save**.

### Live Call and the floating bar

Press **Option L** (or choose **Live Call** from the menu bar or Quick’s empty state) to
keep listening continuously during a meeting or lecture without waiting for cloud audio
transcription:

- **On-device transcription:** Slipglass streams call audio through Telegram’s Apache-2.0
  **TinyASR** engine locally on your Mac (Apple Silicon and Intel). Models download once
  on demand from Hugging Face into `~/Library/Application Support/Slipglass/models/tinyasr/`
  and can be removed anytime from **Settings → Sharing → Live Call speech**.
- **Languages:** Choose **Auto (EN, RU, UK)** (default, automatic detection via `tinylid`),
  **English**, **Russian**, or **Ukrainian** from **Settings → Sharing** or the floating bar’s
  `⋯` menu.
- **Instant answers:** When a question comes up, press **Option S** or click **Answer** on
  the floating bar (or the live timer chip in Quick’s header). Slipglass sends only the recent
  transcript excerpt from the rolling 90-second in-memory buffer to your selected provider
  (Codex or your own API) and keeps Live Call listening for the next question.
- **Floating bar:** By default (**Settings → Sharing → Floating bar → During Live Call**),
  the compact native bar appears only while Live Call is active, showing live audio bars,
  timer, language badge, **Answer**, **Capture screen**, **Pause/Resume**, **Stop**, and `⋯`.
  Switch **Floating bar** to **Always** if you want quick access on screen even when idle.
  Drag anywhere on the bar to move it; each display remembers its position. The bar uses
  the same window protection (`NSWindow.sharingType = .none` plus opt-in **Extra capture
  protection**) as the main overlay and never steals keyboard focus.

### One-shot call audio and microphone dictation

When Live Call is off, pressing **Option S** immediately starts a one-shot call recording.

Once the transcript is ready, Quick replaces the current chat and draft with
a new conversation. If recording or transcription fails, or you cancel before
the transcript arrives, Quick keeps both. Finish or stop an active reply before
starting a call question.

- **Tap Option S** to start. Wait for the red timer, then tap again to stop
  and start a new question. The selected provider transcribes the clip before
  answering. This extra request takes time and can cost more. OpenRouter uses
  [Whisper](https://openrouter.ai/blog/announcements/announcing-audio-apis/).
  For [DeepSeek speech recognition](https://api-docs.deepseek.com/guides/asr/),
  use `https://api.deepseek.com/v1` as the base URL. Other API providers
  need a chat model that accepts audio. A second tap during startup cancels.
- **Hold Option S** for at least 0.35 seconds and release to send. If you
  release before the audio stream is ready, Slipglass discards the attempt.
- **Click the microphone** to dictate into the current conversation. Allow
  microphone access on first use. **Transcribe** sends the clip to the
  selected provider. Review the text appended to your draft before pressing
  Return to send it. Option S never submits microphone audio.
- **Escape** or **Cancel** discards an unsent recording. Cancelling during
  a hold also prevents submission on release.

After one minute, Slipglass discards the clip without sending it. Hiding the
panel cancels Research dictation. Quick can keep recording while hidden
only with a red menu bar indicator. Changing the window protection mode
cancels recording.

## Sharing a monitor

Slipglass disables window sharing (`NSWindow.sharingType = .none`) by default so
the overlay stays visible on your own screen. Because Apple marks this setting
as legacy, full-screen sharing and screen recording can still capture the panel
depending on the app and macOS version — always check what others see from
another device before sharing sensitive content.

1. In Zoom Workplace → Settings → Share Screen → Advanced, turn on
   **Use Mac System Picker for screen sharing**.
2. Set **Menu bar icon** in **Settings → Sharing**. **Hide during Zoom** hides
   it while Zoom runs. **Never** removes it entirely. Use Option Z and the
   sliders button or reopen Slipglass from Applications to reach Settings.
3. To test what others see, share the desktop, open an empty panel with
   Option Z and view the stream on a second device.

For recorders or macOS versions where window sharing protection alone is
ignored (such as legacy `AVCaptureScreenInput` / `CGDisplayStream` capture or
older <kbd>⌘⇧5</kbd> screen recording), **Settings → Sharing → Extra capture
protection** (off by default) adds an experimental protected video mask to both
Slipglass windows. Because macOS disables protected media layers locally
whenever a display capture stream is active, turning this option on can hide
Slipglass on your own screen during screen sharing or recording. Tooltips,
system dialogs and other macOS controls can still appear.

## Privacy

- Option S and Live Call (Option L) read system output according to **Settings → Sharing → Call audio from**
  (**All system audio** by default, or only the selected app if you isolate one). Both always
  exclude Slipglass itself and your microphone. While Live Call is listening, audio is transcribed
  entirely on-device via TinyASR and kept only in a rolling 90-second in-memory transcript buffer;
  nothing is sent to your LLM provider until you press **Option S** or click **Answer**.
- Quick does not require access to Documents. Each Codex process runs in
  an empty temporary folder with direct access to Documents, Desktop and
  Downloads restricted. Research can still read files you explicitly select
  through the native file picker.
- Microphone access is requested during initial setup (or on first dictation if
  skipped). Dictation sends audio to the selected provider separately from your
  chat, without its history.
- Outside a collection, Option A sends an image immediately. By default it captures the active window.
  **Settings → Overview → Capture** lets you switch to the display under the pointer.
- Slipglass keeps conversations, versions and images in memory. Codex normally
  reuses a temporary thread. A retry or branch switch may resend the images.
  Chat Completions sends previous messages and images to the configured
  endpoint with each follow-up. Neither pane replays a recording. Follow-ups
  use its transcript. The provider and CLI have their own data
  and retention policies.
- Slipglass stores API keys in Keychain and saves settings and instructions in
  local preferences. Your instructions go to the provider with your questions.
