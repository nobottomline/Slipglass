# Changelog

All notable changes to Slipglass are documented in this file.

## [0.7.4]

- Cleaned up the menu bar by removing the redundant version row, last-pressed shortcut diagnostics, and manual Reconnect Shortcuts item.

## [0.7.3]

- Removed Zoom Mode and switched Slipglass to macOS window sharing protection by default so the overlay stays visible on your own screen during screen sharing.
- Kept the protected video mask as an opt-in Extra capture protection toggle in Settings → Sharing (off by default).
- Updating from an open Settings window now reopens Settings → Overview on relaunch; updates triggered outside Settings relaunch quietly in the menu bar.
- Settings → Overview hides Screen & System Audio and Microphone rows once access is granted, and surfaces Confirm Access automatically if macOS declines direct capture.
- Streamlined two-step onboarding (Permissions → Answers) with cleaner, shorter copy.

## [0.7.2]

- Redesigned dictation in Quick and Research as a single-row inline composer bar with a live scrolling dotted audio waveform, Cancel (`✕`), Stop to draft (`■`), and Transcribe & Send (`↑`).
- Background update checks no longer pop Sparkle's alert window over your screen or screen share.
- Available updates appear quietly inside Slipglass: in the menu bar, Settings → Overview, and a subtle dot on the Quick panel's Settings button.
- Automatic background update checks now run even when Screen sharing is set to Always or Zoom Mode is active.
- Checks deferred during onboarding, recording, or area selection run as soon as that step finishes instead of waiting 24 hours.

## [0.7.1]

- Web search stays in place when you switch back to Codex. The switch no longer animates as if you just turned it on.
- While an answer is streaming, Stop replaces the Send button in place and switches back to Send as soon as you type a follow-up.
- Settings shows a saved API key as soon as you open Your own API.
- Switching tabs quickly keeps your latest selection and text edits on screen.
- Renamed the internal modules, web bridge, and build scripts to match Slipglass.

## [0.7.0]

- Rebranded the macOS overlay to Slipglass (`com.greatlove.slipglass`) with a native macOS app icon.
- Redesigned Quick, Research, and Settings in React, TypeScript, and Radix UI with light and dark themes.
- Added two-step onboarding that requests Screen & System Audio, macOS 15 direct capture confirmation, and Microphone permissions upfront.
- Added universal system audio capture (`All system audio`) alongside per-app isolation for calls and browsers.
- Added multi-folder course indexing (up to 12 folders) with background pre-indexing for instant Research sessions.
- Added one-click in-app updates powered by Sparkle 2 with EdDSA verification.
