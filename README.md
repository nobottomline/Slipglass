# LumaKey

Ask about a window or a short excerpt of a call from the macOS menu bar.
The floating panel keeps the current conversation. Equations render with bundled KaTeX.

## Continue a conversation

Type below the answer and press Return or click the arrow. A follow-up never
captures the screen or records sound. You can also start with a typed question.
Scroll up to see earlier messages. Option Z hides the panel without losing
your draft. Start a new chat from the title bar for a separate task.
Changing the provider, credentials or instructions clears both panes.

For a question split across photos, keep the panel open, switch to the next
photo and press Option A again. Quick keeps earlier answers and adds the
next page. If it is still answering a screenshot, it cancels that reply and
solves the unfinished pages together. Capturing with the panel hidden starts
a fresh task. Each conversation accepts up to eight images totaling 24 MB.

While Quick is answering, type a clarification and press Return. For example,
send just `1` to select the first variant on a screenshot. The square still
stops the reply. Codex can change direction in the current turn. If that
turn has ended or cannot accept input, LumaKey retries with the clarification
and the original images. Chat Completions always restarts the request, which
may incur an additional charge.

Both panels draw function graphs from a structured `plot` block. Ask for
a graph along with the solution. Dashed lines mark asymptotes and hollow
dots mark excluded points. Curves are sampled from the model's expressions.
Check the formula, domain and marked points against the question.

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

## Research a question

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
Replacement requests may incur additional charges.

Use the paperclip to select several images, or add individual PDFs, Markdown
and text documents before the first question instead of choosing a folder.
The image picker accepts PNG, JPEG and HEIC. Images are sent with the question.
The microphone adds a transcript to the Research draft for review. Escape
discards an unsent recording. Option A and Option S always target Quick.

To reuse a course, open **Settings → Research → Choose Folder…** and save.
Each new Research chat opens that folder. Remove it in Settings to forget
the default, or use × in Research to detach it from just that chat.
If the saved folder is unavailable, choose another one or remove it to
continue. Changing the default leaves existing conversations intact.

Click **Choose folder** in Research for a one-time selection. The macOS file picker
can appear on a shared screen. Pick a folder containing only material you
want the selected provider to use. LumaKey reads its PDF, Markdown and plain text files,
including subfolders, into a temporary index on this Mac. Once you submit,
the model can request file names, excerpts, text sections, page previews and
full page images. **Settings → Answers → Web search** also applies when a
folder is open. With search on, Codex can compare course material with
public sources. A query may disclose course details. Turn search off before
working with sensitive information.

Research can run Bash scripts and Python 3 with or without a folder. For
example, ask it to verify a calculation using Python and cite both the
lecture and a public reference. Bash works in a temporary directory on
this Mac. It can read extracted course text, write scratch files and send
command results to the selected provider. It has no direct network access. Codex searches
the web separately. Stop discards the working directory. Each command has
20 seconds and 24 KB of output.

Python requires a local Python 3 runtime. LumaKey checks Command Line Tools,
Xcode, then standard framework and Homebrew locations. Third-party Python
packages may be unavailable. Quick chat never runs commands.

Click the step count to see what the agent did. Click a numbered reference
or a file under the answer to check the page in place. A page button confirms
the page was opened. Check the original for accuracy. For text files, page
numbers refer to sections of up to 4,500 characters.

Research starts with the selected Quick conversation, including the original
images and any call transcripts. An unfinished Quick answer is excluded. Both
panes then proceed independently. To include later pages, open Research from
the latest Quick answer. This replaces the previous Research conversation.
Copy, retry, version switching and editing work within each pane. Option Z
hides both panes together. Closing Research discards its chat and index.

## Try it

Use macOS 15 or later, a Swift 6.2+ toolchain with the macOS SDK, Node 22+ and npm.
Run `./script/build_and_run.sh`. The first build downloads pinned Swift and JavaScript dependencies.
The bundle is staged in `dist/LumaKey.app`. Signing is ad hoc by default. Set
`LUMA_SIGN_IDENTITY` to a local signing identity for stable permission grants across rebuilds.

Open Settings and grant Screen & System Audio Recording access. Relaunch LumaKey
if macOS requests it. With Settings open, press Option A to check the shortcut
without taking a screenshot. A checkmark on the Shortcuts tab confirms delivery.
If registration fails, choose an alternative or free the shortcut and retry.
Save and focus the window you want to ask about. In Telegram for Mac,
wait for the photo to finish opening before you capture it. When LumaKey
recognizes the full-screen viewer, it targets the photo window and keeps
the panel above it. If the viewer size is ambiguous, try again once it settles.

Choose Codex or an HTTPS Chat Completions endpoint on the Answers tab. For Codex,
install the CLI and sign in with ChatGPT. LumaKey checks the account and input
modalities before submitting anything. GPT-6.3 Astra accepts audio, text and
images in the tested Codex CLI 0.179.0 catalog. GPT-6.2 Sol accepts only
text and images. Select GPT-6.3 Astra in Answers for voice questions.
For **OpenAI-compatible API**, enter the HTTPS base URL, key and model ID.
The **OpenRouter** button fills in `https://openrouter.ai/api/v1`. Enter the
model ID in `provider/model` form. Omit `/chat/completions` from the base URL.
Choose a vision model for images and scanned pages. Native web search is
available through Codex only. API requests may be billed separately.

## Reasoning and web search

Under **Settings → Answers → Codex subscription**, choose **Reasoning**.
Low keeps answers fast. Try High for a difficult question. The list comes from
the installed Codex CLI. On the tested Astra account it includes Low, Medium,
High, Extra High and Max. Save to apply it to the next question or retry.
The current chat and draft stay in place.

Turn on **Web search** to let Codex look up public facts when needed. You can
also ask explicitly for a search. A search indicator appears when Codex reports
a web lookup. Click an HTTPS citation to open it in your default browser.
A link alone does not prove the model checked the page.

Web search is off by default. Search queries can disclose information from the
conversation to search providers. Leave it off for sensitive material.
Switching it starts a fresh Codex thread on the next question using the visible
conversation and any retained screenshot. Previous audio is never replayed.
Dictation stays on Low with search off. Custom API settings are independent.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| Option A | Send the front window, or the display under the pointer if explicitly selected |
| Option S | Tap twice to start and send call audio, or hold and release |
| Option Z | Hide or recall the panel, including while an answer streams |

Shortcut assignments take effect immediately. With Settings visible, Option A
and Option S only test key delivery. Option Z always shows or hides the answer,
including a previous answer. Close Settings before asking a question. The menu
shows the last shortcut received during this session and the time it arrived.
If Option alone does not reach the app, try the Control–Option alternative
next to the recorder. Use Reconnect Shortcuts in the menu to retry registration.

## Call audio and dictation

In **Shortcuts**, select the desktop call app. Enable **Start recording immediately**
for one-press capture. Otherwise confirm the first recording in the panel. Save
and close Settings. Get everyone’s consent before recording.

- **Tap Option S** to start. Wait for the red timer, then tap again to stop
  and start a new question. The selected provider transcribes the clip before
  answering. This extra request takes time and can cost more. OpenRouter uses
  `openai/whisper-large-v3`, DeepSeek uses its ASR endpoint and other API
  providers need a model that accepts audio. A second tap during startup cancels.
- **Hold Option S** for at least 0.35 seconds and release to send. If you
  release before the audio stream is ready, LumaKey discards the attempt.
- **Click the microphone** to dictate into the current conversation. Allow
  microphone access on first use. **Transcribe** sends the clip to the
  selected provider. Review the text appended to your draft before pressing
  Return to send it. Option S never submits microphone audio.
- **Escape** or **Cancel** discards an unsent recording. Cancelling during
  a hold also suppresses submission on release. Once audio has been sent,
  cancellation cannot recall it.

Recordings expire after one minute. Hiding the panel discards Research dictation.
Quick can keep recording while hidden only with a red menu bar indicator. Changing the window
protection mode cancels recording.

## Sharing a monitor

1. In Zoom Workplace → Settings → Share Screen → Advanced, turn on
   **Use Mac System Picker for screen sharing**.
2. In **Settings → Sharing**, set **Sharing compatibility** to **While Zoom
   is open** for Zoom alone or **Always** to keep the panel available after
   Zoom quits, including when sharing in a browser.
3. Set **Menu bar icon** independently. **When Zoom is closed** hides it while
   Zoom runs. **Never** removes it entirely. Save. Use Option Z and the
   sliders button or reopen LumaKey from Applications to reach Settings.
4. Share the whole desktop and open an empty panel with Option Z. Check on
   another device that only you see it. Repeat after updates or source changes.

For manual activation, choose **Manual** and keep the icon visible.
Choose **Zoom Mode…** from LumaKey’s menu while Zoom is running.

Sharing compatibility disables the extra video mask for both LumaKey windows.
It relies on a legacy macOS window setting that some recorders ignore. Other
recorders or a different Zoom configuration may show your content. Tooltips,
system dialogs and other macOS controls can still appear.

## Privacy

- Get participants' consent before recording. Choose the desktop call app in Settings.
  Option S can include all sounds from that app. It excludes the microphone and
  does not capture browser tabs. Browser sharing compatibility only affects the panel.
- Quick does not require access to Documents. Each Codex process runs in
  an empty temporary folder with direct access to Documents, Desktop and
  Downloads restricted. Research can still read files you explicitly select
  through the native file picker.
- Only the microphone button requests microphone access. Dictation sends audio
  to the selected provider separately from your chat, without its history.
- A capture requires macOS Screen & System Audio Recording permission. Check the window
  before pressing the shortcut. A screen question sends an image immediately.
- LumaKey keeps conversations, versions and images in memory. Codex normally
  reuses a temporary thread. A retry or branch switch may resend the images.
  Chat Completions sends previous messages and images to the configured
  endpoint with each follow-up. Neither pane replays a recording. Follow-ups
  use its transcript. The provider and CLI have their own data
  and retention policies. API keys live in Keychain. Settings and instructions stay in local
  preferences. Do not put secrets in instructions.
- If visibility is uncertain, hide the panel before sharing or share only the
  specific application window you want others to see.

## Checks

`swift test` runs synthetic checks. `LUMA_CHECK_CODEX=1 swift test --filter syntheticVoice`
also sends synthetic speech using the local ChatGPT account and consumes quota.
`LUMA_CHECK_SEARCH=1 swift test --filter liveSearchAndEffort` uses the same
account to check a real web search and a follow-up at a different effort.
`LUMA_CHECK_COURSE=1 swift test --filter liveCourse` sends a synthetic scanned
lecture to Codex and checks the revised rule, page, Python verification,
public search and follow-up.
`./script/verify_research.sh` uses the same account and a generated PDF to
exercise the app, including live steering after opening a page, cancellation
and resizing.
Both checks consume Codex quota.
`./script/build_and_run.sh --verify` opens a temporary app instance, checks math rendering,
sanitization and panel hiding, then exits. `--demo` opens an example without sending a question.

Run `./script/verify_setup.sh --chat` for the chat controls with synthetic
images, audio and API responses. This check does not capture the desktop.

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
