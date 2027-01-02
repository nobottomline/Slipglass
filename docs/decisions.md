# Design decisions

## One question, two sources

A nonactivating AppKit panel keeps focus in the source application. SwiftUI handles
preferences and controls. WebKit renders bundled Markdown and math with network access
blocked by content policy. An incomplete math span stays out of the streamed answer
until its closing delimiter arrives. The original answer remains available for copying.

ScreenCaptureKit provides both single-frame capture and app-filtered audio.
Using the same framework avoids a virtual input device and a second audio routing path.
Window selection usually uses the front application's top visible normal window,
without Accessibility permission. Telegram's [photo viewer](https://github.com/TelegramMessenger/telegram-macos/blob/46a3378ec05122a2adddd6ba32e0419f6c770a26/packages/GalleryUI/Sources/GalleryUI/GalleryViewer.swift#L303-L318)
uses a screen-sized popup above that window. Select the viewer by owner,
level and display bounds. Reject ambiguous large popups instead of capturing
a chat behind them. Recheck the target before and after the screenshot.
Raise the answer panel one level above the viewer only while it is present.
Stop checking metadata when the panel hides or Telegram loses focus. A missing window does not authorize a full display capture.
Likewise, an unavailable call app never authorizes global system audio.
Capture exclusion in our own filter does not control another recorder's filter.

## Shortcut and permission checks

The app owns its Carbon handler and requests exclusive registrations on the
application event target. The previous shared registrations could succeed
even when another process held an exclusive reservation. Keep registrations
through menu tracking. Release them for shortcut editing and re-register on
wake, session activation or explicit retry. KeyboardShortcuts still supplies
the editor and the stored assignments. Its recorder notification is tied to
the pinned version and must be checked when upgrading.

A reservation alone cannot confirm physical delivery. While Settings is visible,
screen and audio shortcuts report delivery without starting a question.
The panel shortcut still toggles the answer. Conflicts leave menu commands
usable and surface Check Shortcuts… in the menu alongside Retry in Settings.
Opening the menu refreshes registrations automatically, so diagnostic shortcut
history and a manual Reconnect Shortcuts item stay out of the status menu.
Only the user can change an assignment.

The overview requests screen access explicitly. Check it again when the app
regains focus and before a new capture. Never queue a question across a permission
prompt, since the foreground window can change while System Settings is open.
When an answer panel would appear outside the display under the pointer, move
it back into view without activating the assistant.

## Explicit submission

The voice path buffers mono PCM locally until submission. Streaming audio
during speech could reduce latency, but would transmit a question before the user submits.
The one-minute deadline discards the buffer. Cancellation cannot retract data already sent.

The Codex path starts an ephemeral, read-only thread at capture time so setup can overlap
recording. It uses the installed CLI over standard I/O and does not read login tokens.
The CLI requested Documents access even with an empty temporary working
directory. A read-only thread starts too late to control CLI initialization.
Keep a private temporary directory per process, align PWD with it and disable
shell snapshots and host skill discovery. Apply a narrow sandbox-exec deny
list to Codex itself, including model discovery. Resolve the home directory
to its kernel path without probing Documents, Desktop or Downloads. The
launcher is a private macOS dependency. Fail closed if it is unavailable.
This preserves the CLI login and avoids a second copy of credentials.
Explicit Research selection stays in the host process. Quick answers start there with explicit instructions,
no environments and no dynamic tools. Disable memories and external
memory import. These experimental options were tested with CLI 0.179.0.
This is not an OS isolation boundary. Use a trusted CLI configuration. A retry uses a separate process until the new answer succeeds. Low and Medium turns without search have a 90-second deadline. Allow five minutes for High or web search and fifteen for Extra High or Max. No API fallback occurs on quota or login failure.

The HTTPS adapter streams Quick replies with Chat Completions. The official
DeepSeek host uses tools/asr for audio followed by a text completion on the same host.
Keychain entries are scoped to the configured base URL and redirects are refused.
Model availability, audio compatibility and pricing depend on the provider.

## Follow-ups in the answer panel

The current task owns one in-memory conversation. Hiding the panel leaves
it intact. A new call question, capture from a hidden panel, explicit reset,
provider or instruction change, or replacement key clears it. The nonactivating panel accepts typing on click. Return and the
send button share a single submission path. Completed messages remain visible
when a follow-up fails. Partial text never becomes part of the next request.

Codex reuses its ephemeral thread across turns. Turn IDs separate streamed
answers. Interrupting a request stops the process. Rebuild a new thread
from the visible branch, including retained pages. Stateless Chat Completions
receives the previous role-tagged turns on every follow-up. Transcribe a call
in a separate request before answering, even if the model can reason over
audio directly. This costs one more request but makes the original question
available for editing, retry and Research without replaying the recording.

## Reading a streaming answer

Measure the distance from the bottom before replacing the active Markdown.
Follow the bottom only within one pixel to accommodate fractional offsets.
Otherwise preserve the reader's position, including on the final chunk.
Reserve the question toolbar and thumbnail dimensions before the first
chunk. WebKit receives small re-encoded JPEGs once per conversation revision.
Original PNGs stay in the native history for copy, edit and retry.

## Actions belong to answers

Each completed answer owns its copy and retry controls. WebKit sends an
action, a render revision and an answer index. The app rejects stale revisions
and copies the selected source text from memory so equations survive pasting.

Retry sends the original question and the visible history before it. Mutating
a live Codex thread would include the discarded answer and any later turns.
A new thread can use the original in-memory screenshot without recapturing.
For voice questions, use the transcript as the original prompt.

Commit a new version only after a successful response. Each inactive version
keeps its continuation so returning to it also restores later questions.
Switching versions makes no request. The next Codex message rebuilds context
from the selected path. Clearing the task drops all versions together.

## Local windows and desktop sharing

The 0.3.1 presentation window duplicated the desktop. It accepted no input
and a Zoom participant could see both its title bar and the answer panel.
A user should keep working in the original desktop. The presentation stream
and its separate window were removed.

Apple describes [NSWindowSharingNone](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none)
as a legacy value. We keep it for compatibility and use an opaque media sample
as an alpha mask on each window's content. The
[protected layer](https://developer.apple.com/documentation/avfoundation/avsamplebufferdisplaylayer/preventscapture)
supplies the mask only. AppKit, SwiftUI and WebKit handle input and drawing
normally. Windows have no independent opaque frame, shadow or title bar.
This follows the [published AppKit mask experiment](https://zenn.dev/d_date/articles/macos-capture-protection-preventscapture?locale=en).
Apple documents protection of video data. The compositing result for a view
mask depends on the capture path and is not a system privacy guarantee.

A missing frame must not leave an invisible window intercepting clicks or
expose an unprotected view. Rebuild the sample on renderer loss and hide the
window if it cannot recover. Renderer failure must never disable protection.
The synthetic QA harness removes the mask as a negative control. Menus,
system dialogs and tooltips are separate surfaces.

### Zoom on macOS 15.7.3

During a whole-display share with Zoom's own picker, 0.3.2 disappeared
from the presenter's Mac until sharing stopped. The window was on screen
according to WindowServer and the renderer reported readiness. Neither
signal proves that the local user can see the final composition.

With Use Mac System Picker enabled, a participant saw the ordinary red
control. The presenter also saw a blue window using only NSWindowSharingNone.
The protected video sample disappeared locally and remotely. The visible
setting alone cannot identify the capture path used by Zoom.
[Filter changes](https://developer.apple.com/forums/thread/808016) may alter
what participants see even while the same window remains open.

A second share with Zoom Workplace 7.1.9 reproduced the result using a
borderless, nonactivating panel over a moving counter. The presenter saw
the panel before and after reopening it. The receiving phone showed only
the underlying counter. The result applies only to the tested Zoom and
macOS configuration.

The installed LumaKey 0.3.3 build also passed a whole-display share with
Zoom Workplace 7.1.9 (88375) on macOS 15.7.3. With Use Mac System Picker
and LumaKey’s Zoom mode enabled, the presenter pressed Option Z and saw
the empty answer panel on the Mac. A participant viewing the share on a
phone saw the desktop behind it. Repeat this check after updates or a
source change. A subsequent Option A and follow-up worked for the presenter.
Settings, meeting recordings and Discord remain unverified.

In 0.3.3, the compatibility option required explicit consent for one
running Zoom process. Both windows leave the screen before their mask
changes. Reopening requires user action. Warn about existing content and
keep it unless the user expressly clears the conversation. Preserve the
settings draft. Restore the default when Zoom exits or the user turns
the option off. A running Zoom process does not indicate an active share
or which picker was used. A virtual display
would require a private API to create the display, a separate source
selection in Zoom and continuous capture of the original display. The
tested configuration avoids those requirements.

### Opt-in Zoom automation and recording controls in 0.3.4

Users can opt in once to enable compatibility whenever Zoom runs. Apply
the same transition at startup and on launch, and restore the video mask
on process exit. Older settings retain manual activation. The menu item is
an independent system surface, so remove it entirely when its visibility
policy calls for that. Panel controls and Finder reopen remain available.

By default, confirm voice capture inside the existing panel. Cancel restores
prior visibility without exposing a hidden chat. Keep a visible recording timer
or red menu item. A protection change or hiding the last indicator cancels
the recording without sending it. No raw audio is sent before submission.

### One-press voice capture in 0.3.5

Instant recording is a saved opt-in. Older settings keep the first in-panel
confirmation. Both paths use the same filtered call audio stream and timeout.
A second press before the stream becomes ready cancels startup. Once the
timer is visible, a second press stops capture and submits one recording.
Keep the recording window through completion so key repeats cannot replace
an in-flight answer. Removing the last indicator cancels capture regardless
of whether Zoom compatibility is automatic.

### Voice gestures, dictation and sharing in 0.3.6

The call shortcut uses press and release events from the same Carbon registration.
A tap leaves the recorder running. A hold of at least 350 ms submits on release
only if that press started the current recording. Cancel invalidates the gesture.
Reserve Escape for capture and include the shortcut modifiers for a held call key.
A reservation conflict prevents recording. This avoids sending on release after a
failed attempt to cancel. Losing the final indicator also discards the clip.

Microphone dictation uses AVFoundation and the same bounded audio buffer.
It never falls back to system audio. Transcribe sends a standalone request and
appends editable text to the draft. A separate Codex thread keeps transcription
out of the current conversation. DeepSeek dictation stops at ASR. Interrupted
capture discards the clip so a partial recording cannot become a request.

Using a browser for sharing exposed a dependency on Zoom’s lifetime. Always
keeps compatibility enabled across Zoom launches and exits, with the same
capture limitations as manual mode. The icon policy still follows Zoom
independently. Existing installations retain their previous policy until changed.

### Codex reasoning and public search in 0.3.7

The CLI reports the model’s supported efforts via `model/list`. Limit the
picker to single-answer levels. Ultra allows delegation and Persistent is
for open-ended work. Validate the chosen value again on each `turn/start`.
Reasoning belongs to a turn. A follow-up can change it without rebuilding
the chat. Low preserves previous behavior when settings omit the field.

Native search needs built-in tools. With `isolatedDynamicTools` enabled,
the CLI returned a plausible link without a search even when `web_search`
was set to live. Search-enabled threads request native search with no
environment and a read-only sandbox. Disable shell, app, browser and
computer tools. An empty MCP config merges with inherited entries, so
disable individual entries from the effective configuration and check
thread status before submitting any input. Never log configuration values.
The CLI may still load its own global instructions. Keep a trusted CLI setup.
Search-off threads and dictation retain dynamic-only isolation.

A search setting change takes effect on the next question. Rebuild its
thread from the selected history and retained screenshot, as for a branch
switch. Ignore commentary deltas and show search progress only on a real
webSearch item. Treat all Markdown as untrusted. Keep web content outside
the answer view. Only a clicked HTTPS link without credentials can open
in the system browser.


### Course research and command execution in 0.4.1

Keep the system integration and existing conversation native. A second
WKWebView hosts a bundled React interface inside the same panel. The
research conversation can stream and open a page while preserving the
first answer and draft. The panes share one visibility policy and collapse
to the research view when the available width is below 674 points.
Changing an earlier version or resetting the task cancels dependent work.
The content process receives display state and can request an opened page
by message index and source ID. It cannot choose a filesystem path.

A separate ephemeral Codex App Server thread owns the investigation.
All Research threads expose a host-provided Bash tool. Selecting a course
adds tools to list documents, search, preview, read a page and calculate.
Keep the native Codex shell disabled and the agent environment list empty.
With web search off, require a dynamic-only thread. When search is enabled,
combine dynamic tools with native search and apply the same MCP status and
sandbox checks as quick chat. Disable sending while a course index is missing.
A failed index cannot silently switch the task to web-only mode. Instructions
tell the model to keep local information out of queries. This is a request
to the model, not a guarantee about query contents. Warn before submission.
Never copy research answers into the quick conversation automatically.

Bash starts on demand through macOS sandbox-exec. The sandbox profile is
a private system interface. If the launcher or profile fails, return an
error without retrying outside the sandbox. Give each thread a private
temporary directory. Export up to 64 MiB of extracted text to read-only
files by document ID, with form feeds separating pages. Continue to offer
the original page tools for omitted documents. Scratch files persist across
commands. Close inherited descriptors, replace the environment, skip shell
startup files and deny network access. Each call owns a process group.
Stop it on cancellation, timeout, excess output and normal exit. On normal
quit, wait for closing Research workers to release their temporary files.
A forced termination can leave temporary files behind.

Read regular files through no-follow descriptors. Skip hidden files, links,
packages and locked documents. Limit each snapshot to 12,000 entries,
160 documents, 4,000 pages and 192 MiB of input. A single file is limited
to 64 MiB and UTF-8 text to 4 MB. PDFKit supplies up to 16,000 characters
per page. Vision indexes up to 32 sparse pages in English, Ukrainian and
Russian when those recognition languages are available. SQLite FTS5 indexes
terms and prefixes in memory. Search can miss diagrams and formulas.
The agent can inspect page images directly, including pages beyond the OCR
limit. Budget 16 calls and 12 images per turn. The calculator uses bounded
floating-point arithmetic. Bash supports more involved computations.

Tool results and model output are untrusted. Bind citations only to pages
read from this snapshot, including earlier turns that checked the same page.
Keep previews and search hits separate from opened pages. Allow clicked HTTPS links in course
replies only when web search is enabled. Closing the source viewer returns to the same scroll
position. Opening a source never makes another model request.

### Collecting pages and selecting an area in 0.6.0

Use separate Add and Send shortcuts. Holding Option between photos changes
how other apps interpret arrow keys and clicks. Releasing a modifier should
never submit a question. Keep the ordinary single-shot path when idle.

Quick starts each capture on the key press and drains results in press order.
A pending Send waits for the queue. A failure stops submission until the user
retries the capture or explicitly sends the thumbnails they can see. A batch
started from a hidden panel keeps the previous draft aside until Send or Cancel.
Hiding Quick preserves the batch so the user can turn the page. Opening Settings,
ending the session or putting the display to sleep discards it. Escape belongs
to the picker first, then to the batch. Neither requires a global keyboard monitor.
While the picker is open, reject commands from the transparent composer.
The picker requests window sharing protection, but its controls must remain
visible locally throughout the drag. Never promise that other recorders will
omit the cursor or rectangle.

The picker uses a flipped AppKit view on the display under the pointer. Pass
the clipped rectangle in display-local points to ScreenCaptureKit. Only the
output dimensions use pixel scale. Cancel if the display layout changes.
Never substitute a full screen or window when a crop fails.

### Multi-page questions and independent conversations in 0.5.0

Use the visible Quick panel as the boundary of a multi-page capture. This keeps
the existing shortcut and avoids a second capture mode. Preserve press order
even when screen reads finish out of order. When a new page interrupts an
answer, combine the unfinished pages and discard partial output. Hold the
images in memory through cancellation and failed reads. Enforce both image
count and byte limits on the selected branch before submission.

The book takes a snapshot of submitted questions, completed answers and
images. A pending question can enter Research before its answer arrives.
An index alone does not identify a question after an edit or replacement.
Invalidate the snapshot identity on a branch change. Keep the investigation
independent until the user opens a different source or closes it. Narrow
windows bring Quick forward for capture and recording controls.

The native host owns the selected files, microphone and API credentials.
React receives display names and text, never the key or original image bytes.
Choose documents before starting so the index and available tools stay
consistent. A retry preserves the old branch until the replacement succeeds.
Edits and version switches rebuild the provider context and reset scratch
files so discarded turns cannot leak into the next answer.

Use the same HTTPS base URL, Keychain entry and model for both panes.
Research uses complete Chat Completions responses to validate function
calls before dispatch through the same bounded tools as Codex. Keep native
search specific to Codex. Track closing API jobs as well as Codex workers
so quitting waits for running commands and temporary course files.

### Clarifications, course defaults and plots in 0.5.2

Quick treats an in-flight clarification as an amendment to the visible
question. The screenshot and latest instructions travel together through
editing, retry and the next Research snapshot. Codex receives `turn/steer`
on the current thread with an expected turn ID. The pipe writer serializes
whole lines independently of the blocking reader. Acknowledgement alone
cannot separate the answers. Wait for the matching user message and ignore
the replaced item IDs through completion. On rejection or completion without
a replacement, restart from the visible branch, as for Chat Completions.
Stop and Escape invalidate the generation so late callbacks cannot restart it.

The saved folder is a local bookmark. Resolve it without mounting a volume
or showing a picker and reject a stale or replaced directory. Only Research
indexes it. Keep indexes in memory and respect explicit per-chat overrides.
A missing course must never silently become a web-only question.

AppKit and SwiftUI own windows, shortcuts and the Quick composer. Research
keeps React for its document viewer and tool history. Both panels already
render answers in local WebViews, so they share one plotting implementation
alongside Markdown and KaTeX. A bounded arithmetic grammar and numeric
plot data generate SVG locally. Model HTML, scripts and SVG never cross
that boundary. The plot is a sampled sketch, not a symbolic domain check.

### Steering Research in 0.5.3

The composer addresses the active message by UUID. The host accepts text
only while that message is running. A late submit leaves the draft intact.
Successful input amends the question in the current branch. Cancelling a
regeneration restores the original branch and returns its clarifications
to the draft.

Codex uses the same turn-scoped input as Quick. A rejected steer rebuilds
from the visible conversation and clears evidence from the abandoned run.
Chat Completions has no live input. Research keeps the current tool transcript
and replaces only the pending network request. Finish an active tool, mark
unstarted call IDs as skipped, then append the clarification. This avoids
replaying commands and preserves the tool result ordering providers require.

### Drafts and interactive graphs in 0.5.4

A call replaces the Quick conversation only once transcription succeeds.
A failed start or a cancelled recording leaves the old conversation, its
attachments and its model session available. The recording controls own
the composer through transcription so a late result cannot erase new typing.

Only an explicit paste in the panel reads the clipboard. The native host
selects the destination by first responder. It decodes image data or
selected Finder files locally, applies the same limits as the file picker
and commits a whole batch to the draft. Neither WebView gets clipboard access.

Graph controls reuse the bounded expression parser. A literal integer
fraction carries its reduced denominator so real odd roots work to the left
of zero. Guessing a fraction from rounded decimal digits could create a
branch outside the function's domain. Zoom and cursor reads run locally.

Chat Completions counts dispatched tools across batches. Once the allowance
is used, the model receives the results and a request for a final answer
without tools. This leaves room for synthesis after the last calculation.

### Unified React UI and modular Swift host

Keeping Quick on SwiftUI plus vanilla JS, Research on untyped React JSX, and
Settings on SwiftUI meant maintaining three UI stacks, duplicated composers
and diverging colors. Moving to Electron or Tauri would add heavy runtime
overhead or bridge boilerplate around AppKit, `CaptureShield`, global
shortcuts and `ScreenCaptureKit`; rewriting Markdown, KaTeX, selection and
interactive plots in SwiftUI would duplicate what WebKit already does well.

Keep the native Swift host for everything macOS-specific — window management,
`CaptureShield`, global shortcuts, capture, audio, Keychain, course indexing
and sandboxed Bash — split into focused modules (`Assistant`, `PanelBridge`,
`SettingsBridge`, `ResearchSession`, `AudioController`, `SlipglassWindows`,
`SettingsModel`, `StatusMenu`). Consolidate Quick, Research and Settings into
one TypeScript + React + Tailwind + Radix UI layer rendered inside two local
`WKWebView`s (`panel.html` and `settings.html`).

Preserve every trust boundary and desktop invariant:
- Swift remains the source of truth for drafts, history, credentials, files
  and full-resolution screenshots. WebViews receive display strings and
  downscaled JPEG thumbnails only; API keys and filesystem paths never cross
  the bridge.
- Each draft attachment has its own ID. The JPEG cache can share identical
  bytes, but removing a page must still target the selected copy even if
  WebKit is a render behind or a preview failed.
- Quick sends the displayed conversation and draft revisions with each submit.
  Swift rejects a stale send before changing the draft, so a repeated Return
  cannot steer the reply it just started. Changing chats or starting work
  invalidates any outstanding Quick file selection.
- Capture and the reply share a Quick revision. Queue the capture before
  publishing to WebKit so a clarification sent while the pixels arrive
  stays valid. For uncaptioned pages, add the reading-order instruction
  only to model requests and transcripts. Keeping the visible caption empty
  preserves the reader's position when a streamed answer becomes history.
- Production assets compile to classic IIFE scripts (no `type="module"` over
  `file://`), ship woff2-only KaTeX fonts and enforce `default-src 'none'`
  CSP. Interactive UI tooltips stay inside the DOM (Radix) because native HTML
  `title` tooltips render in a separate window outside `CaptureShield`.
- WebKit pauses CSS transitions while a window is hidden or occluded, so the
  page disables transition durations when `document.hidden` is true and snaps
  live appearance switches. WebContent crash recovery reloads the local file
  URL and republishes fresh Swift state while cancelling any live recording.
- Narrow-width windows lock tab switching to the recording pane, keep Swift's
  pane state aligned with the active recorder for ⌘V routing, and prioritize
  cancelling an active microphone or call recording first on `Escape`.
- Call audio recording starts immediately on the call shortcut without an
  in-panel consent step or a per-user `instantVoice` toggle; screen and audio
  permissions are requested during setup instead of interrupting an active
  session. Older `settings.json` files containing `instantVoice` decode cleanly
  by ignoring the retired key.
- Settings records global shortcuts natively via a local `keyDown` monitor
  instead of private library internals. Release builds (`-c release`) are now
  the default in `script/build_and_run.sh`.
- The UI adopts the layered Focus spatial design: elevated reading sheets over
  a recessed workspace tray, detached floating composer/recording capsule,
  right-aligned minimalist user prompt bubbles with image thumbnails in both
  Quick and Research, and sidebar-driven Settings with native dropdown controls
  (no schematic illustrations or endpoint presets).

### Multi-folder pre-indexing, zero-reflow transitions and native window drag

- **Background pre-indexing and multi-folder support (`CourseLibraryCache`, `CourseIndexManager`):**
  Re-parsing PDFs and running Vision OCR every time Research opened added seconds
  of repeated wait. Default folders now support up to 12 directories (migrating
  legacy single `researchFolder` JSON automatically into `researchFolders`) and
  are pre-indexed in memory at app launch, on Settings changes, and on filesystem
  updates via a debounced `FSEventStream`. Each parsed folder stays cached in
  memory keyed by a fast stat-only metadata fingerprint `(relativePath, size,
  mtime, dev, ino)`, preserving the invariant that no course text or OCR cache is
  ever written to disk. Overlapping or nested folders are deduplicated by
  `(st_dev, st_ino)`. `ResearchShell` writes `../course/manifest.json` alongside
  `D1.txt`, `D2.txt`, … so Python and Bash tools can cross-reference and operate
  across all selected folders without exposing host paths.
- **Keep Quick stationary when Research opens or closes.**
  The panel changes width at its current height. Swift sends the compact width
  in points throughout both transitions. React keeps Quick alone at that width
  and uses the same inset for its split column, preserving the reader's divider
  adjustment on close. The thread stays opaque. A fade based on intermediate
  React widths dimmed content even when its final bounds never changed.

  When Research opens on the left, shifting the WebView origin moves the old
  backing surface outside the visible clip before WebKit paints its replacement.
  Waiting after the resize alone leaves transparent frames. During that handoff
  the clip holds a native-resolution snapshot of its visible WebKit content
  inside the existing capture mask. It exists only in memory. The bridge checks
  the viewport and pane layout and lets a paint pass before releasing the cover.
  A timeout handles suspended pages. The live view stays pinned during the
  CADisplayLink glide (240 ms open, 190 ms close). Reduce Motion skips the glide.
- **Synchronous native window dragging:**
  Relying solely on an async JS `onMouseDown → postMessage('windowDrag')`
  round-trip caused window drags to race with WebKit scrolling, heavy KaTeX
  re-renders, and `focusPane` updates when Research had solved answers. Both
  WebViews now publish header/tray drag rects, excluded interactive rects, and
  open-overlay state (`setDragRegions`) to `SlipglassWebView`, which calls
  `window.performDrag(with: event)` synchronously inside `mouseDown(with:)` at
  0 ms latency while still routing button clicks and open-menu dismissals to
  WebKit.

### Onboarding, upfront permissions, universal system audio and version visibility (0.7.0)

- **Universal system audio capture with optional per-app isolation (`CallAudio`):**
  Hardcoding `CallAudio` to Discord and Zoom left Telegram calls, Microsoft
  Teams, Slack, FaceTime, and browser-based calls (Google Meet, Zoom Web,
  lectures) unusable with `⌥S`. `CallAudio` now defaults to `"system"`
  (`SCContentFilter(display:excludingApplications:exceptingWindows:)` excluding
  only Slipglass itself, with `excludesCurrentProcessAudio = true`) so every app
  and browser tab works immediately. Users who want to isolate one specific app
  can still choose any running application by bundle identifier in
  **Settings → Sharing → Call audio from**; an explicitly selected app that is
  not running never silently falls back to global system audio. Pre-0.7.0 saved
  settings preserve their previously chosen single-app source instead of
  silently widening capture, while new installs default to `"system"` and
  upgrading users can opt into `"All system audio"` with one click in Onboarding
  or **Settings → Sharing**.
- **Upfront onboarding and permission restart recovery:**
  macOS requires quitting and reopening the app after toggling Screen & System
  Audio Recording in System Settings. Previously, once Screen Recording became
  allowed after relaunch, `applicationDidFinishLaunching` skipped opening
  Settings and left Slipglass silent in the menu bar. Requesting screen access now
  persists a one-shot `reopenAfterPermissionRestart` target (`"onboarding"` or
  the active Settings tab) in `UserDefaults` so relaunching returns directly to
  that window and activates it above System Settings. First-run onboarding
  requests both Screen & System Audio Recording and Microphone access upfront in
  a focused two-step flow inside the protected Settings window, eliminating
  mid-session permission prompts when pressing `⌥S` or clicking dictation.
- **Version visibility:**
  `CFBundleShortVersionString` and `CFBundleVersion` are surfaced in the
  Settings sidebar, Onboarding header, and menu bar dropdown.
- **Rebrand from LumaKey to Slipglass (`com.greatlove.slipglass`) and macOS app icon:**
  Renamed the macOS app bundle, executable, UI copy, and bundle identifier to
  **Slipglass** (`com.greatlove.slipglass`, Keychain service
  `com.greatlove.slipglass.provider`, QA suites `com.greatlove.slipglass.qa.*`)
  and added a native 1024×1024 macOS Sequoia squircle icon (`Assets/AppIcon.icns`)
  showing two frosted overlapping glass panes, paired with a matching in-app mark.
  `Settings.load()` performs a one-time migration of saved settings from the legacy
  `app.lumakey.desktop` suite (guarded to the production bundle ID), and
  `Credentials` falls back to reading/deleting legacy `app.lumakey.provider`
  Keychain entries while writing new entries to `com.greatlove.slipglass.provider`.
  `script/build_and_run.sh` automatically selects an installed `Apple Development`
  certificate so macOS TCC permissions persist across rebuilds.
- **macOS 15 ScreenCaptureKit onboarding probe and focus recovery:**
  macOS 15 Sequoia splits screen and system audio permission into two prompts:
  the System Settings TCC switch (`CGRequestScreenCaptureAccess`) and a second
  `replayd` direct-capture confirmation ("bypass the system private window
  picker") triggered on the first `ScreenCaptureKit` capture. Once TCC screen
  access is enabled during onboarding (or post-restart permission recovery),
  `ScreenInput.probeCaptureAccess()` performs a discarded 2×2 local
  `SCScreenshotManager.captureImage` probe so the user approves direct capture
  during setup rather than on their first shortcut press. Accessory windows are
  explicitly brought back to the front after modal TCC/`replayd` alerts dismiss,
  while background permission polling never steals focus from System Settings.
- **One-click auto-updates with Sparkle 2 and GitHub Releases:**
  Integrated `Sparkle 2` (`2.11.2`) as a SwiftPM binary framework bundled inside
  `Contents/Frameworks/Sparkle.framework` with inside-out signing
  (`script/sign_app.sh`) and Hardened Runtime entitlements
  (`Assets/Entitlements.plist`). Updates are verified cryptographically with
  EdDSA (`SUPublicEDKey` in `Info.plist`) against an `appcast.xml` published
  alongside GitHub Releases (`nobottomline/Slipglass`). Scheduled background
  checks use Sparkle's gentle reminder flow (`supportsGentleScheduledUpdateReminders = true`,
  `standardUserDriverShouldHandleShowingScheduledUpdate` always returns `false`),
  so Sparkle never raises an unprotected window over a screen share. Instead,
  available versions surface quietly in the menu bar, Settings → Overview, and
  a dot on the panel's Settings control until the user chooses to install.
  Because background checks never open UI, they stay enabled regardless of
  Extra capture protection; checks deferred during onboarding,
  recording, or region selection are retried once that state clears. Manual
  checks and clicks on the update indicator activate the accessory app so
  Sparkle's update sheet appears in front. When Sparkle triggers a relaunch
  (`updaterWillRelaunchApplication`), Slipglass records a one-shot
  `reopenAfterUpdate` flag only if Settings is already open (non-onboarding) so
  updating from Settings reopens Settings on Overview showing the new version.
  When setup is complete and permissions are healthy, updates triggered outside
  Settings relaunch silently in the menu bar; incomplete onboarding or missing
  permissions/shortcuts still follow the standard startup checks. `script/release.sh` packages a
  Universal (`arm64` + `x86_64`) `.dmg` installer (via `dmgbuild`), notarizes
  and staples both `Slipglass.app` and the `.dmg` when configured, signs the
  `.dmg` with EdDSA, and writes `appcast.xml` pointing directly to the `.dmg`.

### Provider switches and pending settings edits (0.7.1)

Settings sends the saved preference `webSearch` even while the API provider is
selected. Requests still use `searchEnabled`, which restricts search to Codex.
The controller caches `hasStoredApiKey` for the draft endpoint across provider
switches. It checks Keychain without prompting when the endpoint changes, a
write or deletion may have changed the key, or the app becomes active.

Each optimistic edit or navigation command carries a sequence number (`seq`).
Swift returns the last applied number (`appliedSeq`) with each snapshot. The
renderer replays newer pending edits over that snapshot so a delayed reply
cannot reopen a tab or restore old text when a field remounts.

### Inline dictation bar and live microphone levels (0.7.2)

Microphone dictation in Quick and Research stays inside the single-row composer
capsule rather than swapping in the multi-row call-recording bar or replacing
Quick's empty state. While connecting, only the microphone slot shows a spinner;
while recording, the row becomes Cancel (`✕`), a Retina canvas scrolling dotted
waveform, Stop to draft (`■`), and Transcribe & Send (`↑`). `AudioOutput`
computes throttled (~20 Hz) normalized RMS levels directly from its 24 kHz mono
float PCM stream and pushes scalar floats over `window.slipglassPanel.setAudioLevel`
so no raw audio bytes cross into WebKit and no full state snapshots are re-encoded.
Call audio capture (`⌥S`) keeps `RecordingBar` with its timer and source name.

### Removing Zoom Mode and defaulting to `sharingType = .none`

Using `AVSampleBufferDisplayLayer(preventsCapture = true)` as the default mask
caused Slipglass to disappear even on the user's own screen during Discord screen
sharing and macOS `⌘⇧5` screen recording, while the renderer kept reporting
`isReadyForDisplay == true` and the invisible window continued intercepting clicks.
Static analysis and live capture probes on macOS 27.2.1 (Apple Silicon) showed
the root cause inside `SkyLight` and `QuartzCore`:

- Whenever any continuous display stream (`WSDisplayStream` — `SCStream`,
  `CGDisplayStream`, Discord, Zoom, browser sharing, or `⌘⇧5` recording) is active
  in the session, `SkyLight` (`WSDisplayStreamsRunning()`) sets the `"no-drm"`
  flag (`0x10000`) on **every** window's Core Animation render pass, including the
  local physical display, regardless of `NSWindow.sharingType`.
- `QuartzCore` then culls every protected layer (`AVSampleBufferDisplayLayer`,
  `AVPlayerLayer`/FairPlay, `IOSurface` `kIOSurfaceProtectionOptions`,
  `CAMetalLayer` with `kCAImageQueueProtected`, and `CALayer.disableUpdateMask = 0x004`
  `"unprotected"`). When the culled layer is `layer.mask`, alpha drops to `0.0`
  locally as well as in capture.
- All other evaluated alternatives failed to beat public `NSWindow.sharingType = .none`
  (which sets `kCGSAvoidsCaptureTagBit`, SkyLight window tag bit 37):
  - All other 63 SkyLight window tag bits, all `CGWindowLevel` values up to
    `kCGMaximumWindowLevel`, `collectionBehavior` bits, `styleMask` flags,
    `CGSSpace` levels, `NSPopover`, `NSMenu`, `NSStatusBarWindow`, `NSSecureTextField`,
    `PIPViewController`, and hardware cursors either fail to hide from capture or
    break local visibility. (Tag bit 61 `WindowSharingIndicator` also interferes
    with selective-sharing recompositing and can leak when combined with other tags.)
  - `SLSSetWindowCaptureExcludeShape` blocks legacy `CGDisplayStream`, but paints
    an opaque solid gray `RGB(128, 128, 128)` box instead of transparent background
    show-through.
  - `CAContext.secure`, `CASecureIndicatorLayer`, and protected Metal textures
    require Apple-private entitlements unavailable to Developer ID apps.
  - Direct-to-Display hardware overlays are forced back into compositing by
    `SkyLight` (`"no-detach"` `0x1000000`) while any display stream runs.
  - `CGVirtualDisplay` forces users to share a separate virtual display, breaks
    ProMotion/HDR, and leaks displays if a process exits abnormally.

Decision and invariants:

- Remove **Zoom Mode** (`Zoom Mode…` menu item, `zoomSession`, and the 3-way
  `Manual / While Zoom is open / Always` dropdown) completely.
- Default both `AnswerPanel` and `SettingsWindow` to clean `NSWindow.sharingType = .none`
  with no `AVSampleBufferDisplayLayer` mask (`extraCaptureProtection = false`), so
  Slipglass stays visible locally during screen sharing. Because Apple marks
  `NSWindow.sharingType = .none` as legacy and some full-screen ScreenCaptureKit
  paths (e.g., on macOS 15.4) or legacy `AVCaptureScreenInput`/`CGDisplayStream`
  recorders can still capture `.none` windows, the UI and docs state this limit
  plainly and advise verifying from another device.
- Keep the `AVSampleBufferDisplayLayer` video mask lazily initialized behind an
  off-by-default **Settings → Sharing → Extra capture protection** switch with
  explicit copy warning about local disappearance during active capture, preserving
  fail-closed recovery when opted in.
- Keep **Menu bar icon** (`Always`, `Hide during Zoom`, `Never`) independent, with
  `observeZoom()` retained solely for hiding/restoring the status item while Zoom runs.
- Saved settings from earlier versions (`automaticZoom`, `alwaysCompatible`) decode
  cleanly to `extraCaptureProtection = false`, unknown `menuIcon` raw values decode
  as `nil` without discarding settings, and toggling `extraCaptureProtection` or
  `menuIcon` never clears the active conversation.

### Live Call, on-device TinyASR, and contextual native floating bar (0.7.5)

One-shot `⌥S` audio capture requires stopping recording, uploading WAV audio, waiting
for provider-side transcription, and only then streaming an answer — adding 3–6 seconds
of latency during fast spoken Q&A and limiting voice questions to audio-capable models.
Meanwhile, users who are not sharing their screen wanted an unobtrusive control strip
without keeping the full Quick panel open.

Key architectural choices and why:

- **On-device streaming STT via Telegram’s `TinyASR` (`Vendor/TinyASR.xcframework`):**
  Evaluated WhisperKit / `whisper.cpp`, FluidAudio Parakeet TDT v3, Apple `SpeechAnalyzer`
  (macOS 26+ only, breaks macOS 15 support), Deepgram Nova-3, and Telegram’s Apache-2.0
  `TinyASR 0.2.0` (`dkaraush/tinyasr@1aeee838`). `TinyASR` runs pure Rust + Silero VAD +
  `tinylid` on both Apple Silicon and Intel CPUs at 7–9.5× realtime, cold-loads all models
  in ~176 ms, adds only 2.5 MB as a Universal (`arm64` + `x86_64`) dynamic framework with
  zero dependencies outside `/usr/lib/libSystem.B.dylib`, and keeps continuous listening
  100% local (no cloud STT account, billing, or continuous audio upload).
- **Explicit English, Russian, and Ukrainian (`Auto (EN, RU, UK)` + manual lock):**
  Empirical testing on 12 synthesized RU/UK utterances showed `tinylid("en,ru,uk")`
  distinguishes Russian vs. Ukrainian with 12/12 accuracy in ~23 ms, whereas decoding
  Ukrainian with `lang="ru"` degrades into garbled output. Supporting `uk` alongside `ru`
  costs zero additional disk space because `en-ru-uk.tzf` (36 MB) already contains all
  three languages; `en.tzf` (38 MB) gives higher English accuracy. Models download once on
  demand over HTTPS via `URLSession.download` into
  `~/Library/Application Support/Slipglass/models/tinyasr/` (never inside the app bundle)
  and can be cleared anytime from **Settings → Sharing → Live Call speech**.
- **Bounded rolling memory + explicit trigger + warm Codex session:**
  `LiveCallAudio` reuses `CallAudio.makeAudioFilter(bundleID:)` (`excludesCurrentProcessAudio = true`,
  `captureMicrophone = false`, no silent fallback when a specific app is chosen) and feeds
  16 kHz mono PCM into `TinyASREngine` on a dedicated serial queue. `LiveTranscriptBuffer`
  retains at most 90 seconds / 4,000 characters in memory only. Nothing leaves the Mac
  until the user presses `⌥S` or clicks **Answer**, which submits only the text excerpt
  (`[Earlier in call]` + `[Latest spoken]`) to either a pre-warmed Codex session (`.low`/`.minimal`
  effort, `webSearch: false`, concise `liveCallPrompt`) or the user’s configured HTTPS API
  endpoint — working with any text-only model as well as Astra, while keeping Live Call
  listening uninterrupted.
- **Native AppKit `FloatingPillPanel` (contextual by default):**
  Built with pure AppKit (`NSPanel` `.borderless` + `.nonactivatingPanel`, `canBecomeKey = false`)
  rather than a third `WKWebView` (~0 extra RAM, instant frame resize). It shares
  `CaptureShield` (`cornerRadius = 21`, default `sharingType = .none` + opt-in
  `extraCaptureProtection`) and stores its center-X/bottom-Y anchor per display so width
  transitions expand symmetrically without drifting off-screen. Default **Floating bar**
  policy is **During Live Call** (zero idle clutter); **Always** is an explicit opt-in in
  **Settings → Sharing** or the pill’s `⋯` menu.
- **Invariants:**
  - `⌥L` toggles Live Call; `⌥S` answers inside Live Call and keeps one-shot call recording
    when Live Call is idle.
  - Background Sparkle update checks defer while Live Call is active, and display sleep or
    session lock pauses Live Call automatically.
  - Switching speech language while Live Call is active (including while paused) preserves
    the rolling transcript, elapsed timer, and pause state across engine restarts.
  - Quitting Slipglass stops Live Call and waits for any pre-warmed Codex subprocess to
    shut down cleanly.
  - Stillline virtual mic/camera features stay a separate macOS product (different
    System Extension / Core Audio HAL entitlements and installer lifecycle).
