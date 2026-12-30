# Design decisions

## One question, two sources

A nonactivating AppKit panel keeps focus in the source application. SwiftUI handles
preferences and controls. WebKit renders bundled Markdown and math with network access
blocked by content policy. An incomplete math span stays out of the streamed answer
until its closing delimiter arrives. The original answer remains available for copying.

ScreenCaptureKit provides both single-frame capture and app-filtered audio.
Using the same framework avoids a virtual input device and a second audio routing path.
Window selection uses the front application's top visible normal window, without
Accessibility permission. A missing window does not authorize a full display capture.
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

A reservation alone cannot confirm physical delivery. Show only the latest
received shortcut and time in the menu, in memory. While Settings is visible,
screen and audio shortcuts report delivery without starting a question.
The panel shortcut still toggles the answer. Conflicts leave menu commands
usable. Only the user can change an assignment.

The overview requests screen access explicitly. Check it again when the app
regains focus and before a new capture. Never queue a question across a permission
prompt, since the foreground window can change while System Settings is open.
When an answer panel would appear outside the display under the pointer, move
it back into view without activating the assistant.

## Explicit submission

The default voice path buffers mono PCM locally until the second press. Streaming audio
during speech could reduce latency, but would transmit a question before the user submits.
The one-minute deadline discards the buffer. Cancellation cannot retract data already sent.

The Codex path starts an ephemeral, read-only thread at capture time so setup can overlap
recording. It uses the installed CLI over standard I/O and does not read login tokens.
This is not an OS isolation boundary. Use a trusted CLI configuration. A retry uses a separate process until the new answer succeeds. Individual turns have a 90-second response deadline. No API fallback occurs on quota or login failure.

The HTTPS adapter streams Chat Completions, using image_url or input_audio. The official
DeepSeek host uses tools/asr for audio followed by a text completion on the same host.
Keychain entries are scoped to the configured base URL and redirects are refused.
Model availability, audio compatibility and pricing depend on the provider.

## Follow-ups in the answer panel

The current task owns one in-memory conversation. Hiding the panel leaves
it intact. A new capture, explicit reset, changed settings or replacement key
clears it. The nonactivating panel accepts typing on click. Return and the
send button share a single submission path. Completed messages remain visible
when a follow-up fails. Partial text never becomes part of the next request.

Codex reuses its ephemeral thread across turns. Turn IDs separate streamed
answers. Interrupting a request stops the process. The next typed message can
recover the visible text. Only retrying the original screen question can
restore the screenshot after an interruption.
Stateless Chat Completions needs the previous role-tagged messages, including
the original screenshot. A voice recording is never replayed. Keep the ASR
transcript where available and otherwise rely on the first answer.

## Actions belong to answers

Each completed answer owns its copy and retry controls. WebKit sends an
action, a render revision and an answer index. The app rejects stale revisions
and copies the selected source text from memory so equations survive pasting.

Retry sends the original question and the visible history before it. Mutating
a live Codex thread would include the discarded answer and any later turns.
A new thread can use the original in-memory screenshot without recapturing.
For speech without a transcript, the original answer supplies context.

Commit a new version only after a successful response. Each inactive version
keeps its continuation so returning to it also restores later questions.
Switching versions makes no request. The next Codex message rebuilds context
from the selected path. Clearing the task drops all versions together.

## Presenting the desktop

Zoom can include the panel in a monitor share even when a local screenshot
omits it. Apple's [window sharing flag](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none)
cannot enforce another recorder's policy. The user selects a single
presentation window in the meeting client. This keeps app switching possible
on one display and avoids a virtual display driver.

The presentation owns a separate, opt-in ScreenCaptureKit stream. It requires
the current process in the application list, excludes its windows and other
running instances with the same bundle identifier, and omits the menu bar.
A stream failure closes the output. There is no unfiltered fallback.
The window stays behind the user's work. Its video renderer drops frames under
backpressure. The stream explicitly uses sRGB. On a wide-gamut display,
letting two capture stages independently choose the color space can change
even solid test colors. No frame goes to disk or to a model through this path.

Closing the window, quitting, sleep, session deactivation or a display change
ends local capture. The meeting app does not own this stream. End it manually
after the meeting. Verify with a second participant before relying on any
particular Zoom or Discord configuration.
