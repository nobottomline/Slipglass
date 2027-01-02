# Testing Slipglass

Run these commands from the project root after [building the app](guide.md#build-and-launch).
Quit your usual copy of Slipglass first so it releases the shortcuts.
Run the app checks one at a time. They share the build output in `dist/`.

## Local checks

| Command | What it checks |
| --- | --- |
| `swift test` | Providers with test responses, conversation state, course indexing, shell limits and Codex events |
| `./script/build_and_run.sh --verify` | Markdown, formulas, plot coordinates, zoom, drag and cancellation, fractional powers, scrolling and panel visibility |
| `./script/verify_setup.sh --chat` | Page collection, area selection, paste, Settings edits, early Steer, scrolling and call failures with synthetic media and API replies |
| `./script/verify_setup.sh` | The chat checks plus shortcuts, permission prompts, recording controls and live window capture |

Run the last check on an unlocked Mac with the default shortcuts free and
Codex CLI installed. It captures only its own windows. It verifies that both
the panel and settings are excluded by default (`sharingType = .none` with no
video mask, checked against a `.readOnly` control), and also verifies opt-in
**Extra capture protection** with the protected video mask and fail-closed
recovery. The test uses synthetic key events
and a second process to check shortcut registration during menu tracking.
No call app is involved.

For a physical keyboard check, open Settings and press ⌥A. Look for the
checkmark in Shortcuts, then press ⌥Z twice to show and hide the panel.
With Settings open, ⌥A, ⌥⇧A and ⌥R only test the shortcuts.

For a manual capture test, use disposable images and an approved provider.
Close Settings. Press ⌥⇧A on two different images. Confirm two thumbnails
appear in order without a request. Press ⌥R, drag, then cancel with Escape.
Both pages should remain. Repeat the drag and release to add a third page.
Press ⌥A and check that one question contains exactly three images. Try ⌥R
alone on each display and check both corners of the resulting crop. The chat
suite uses a synthetic image for this step and cannot verify real display pixels.

## Live Codex checks

These use your signed-in ChatGPT account and consume quota. The fixtures
are generated for the tests. The web checks make real public searches.

| Command | What it checks |
| --- | --- |
| `SLIPGLASS_CHECK_CODEX=1 swift test --filter steerDuringAnswer` | Send a variant number while Codex answers a screenshot |
| `SLIPGLASS_CHECK_CODEX=1 swift test --filter syntheticVoice` | Send a generated speech clip |
| `SLIPGLASS_CHECK_SEARCH=1 swift test --filter liveSearchAndEffort` | Search and follow up at another reasoning level |
| `SLIPGLASS_CHECK_COURSE=1 swift test --filter liveCourse` | Read a scanned lecture, check a calculation in Python and cite a page |
| `./script/verify_research.sh` | Steer after opening a PDF page in the same turn, check the answer and graph, open a citation and cancel a follow-up |

To include all live cases in the Swift suite, run
`SLIPGLASS_CHECK_CODEX=1 SLIPGLASS_CHECK_SEARCH=1 SLIPGLASS_CHECK_COURSE=1 swift test`.
