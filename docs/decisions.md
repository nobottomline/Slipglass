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

A saved shortcut does not establish that macOS registered it. Settings shows
registration separately from receipt of a key-down event. While Settings is
visible, global shortcuts report delivery without starting a question. This makes
it possible to test the keyboard before granting access or sending anything.
Conflicts leave the menu commands usable. Only the user can change an assignment.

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
This is not an OS isolation boundary. Use a trusted CLI configuration. Each request has its
own process and a bounded response lifetime. No API fallback occurs on quota or login failure.

The HTTPS adapter streams Chat Completions, using image_url or input_audio. The official
DeepSeek host uses tools/asr for audio followed by a text completion on the same host.
Keychain entries are scoped to the configured base URL and redirects are refused.
Model availability, audio compatibility and pricing depend on the provider.
