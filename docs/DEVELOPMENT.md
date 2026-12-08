# Development

Use macOS 14+ with Apple Command Line Tools or Xcode. No third-party dependencies are required. Run `./build.command` to create `dist/Still Focus.app` for arm64 and x86_64. Build output is ad-hoc signed and verified; the script does not update Applications or personal history.

`Source/main.swift` contains top-level app startup. Keep that entry point. The `FocusState` alias distinguishes the State wrapper from a newer SwiftUI macro on the available toolchain.

Shared Codable models are in `Source/Shared`. New optional archive fields preserve compatibility with older history. Notion code is in `Source/Notion`. Never include real tokens or histories in tests.

## Validation

Run `./Tests/test-plan.command`. It uses temporary history and a simulated clock to cover task/break transitions, confirmation before tasks, pause exclusion, waiting, early ending, recovery, productivity totals, and chain ordering/shrink behaviour. It also checks roadmap persistence, legacy archive loading, link validation, active-session guards, manual completion, and task deletion preserving session history. It compiles app definitions without starting the application event loop.

The latest source has passed these scenarios and universal compilation/signature checks. Those checks do not replace visual interaction testing or physical Intel testing.

## Manual checks

Check circle dragging and hover controls, strip placement on multiple displays, hide versus pause, main-window controls, task editor fields/reordering, break completion and next-task confirmation, history editing, and a Notion upload with your own connection. Confirm uploaded duration excludes pauses, breaks and waiting.

## Known limitations

The app is not notarized, has no automatic updater, and does not provide native iOS or macOS Focus integration. Display controls and completion sounds require the process to run. History checkpoints approximately every five seconds; a crash may lose recent unsaved time. The separate hosted web companion is not deployed by this repository's Mac build script.

The existing version 1.2 download is historical. To release a new binary, update bundle version/build numbers, run the checks, package it, and update download links and checksums.

## Water feature validation

The test command also covers water amounts, saved history, serving-size changes, undo, daily rollover, quantity formatting, and protection of unreadable water files. Water storage uses temporary test directories. The installed universal build passed signature verification. Full visual checks of droplet dragging, popover interaction, and hide/show remain to be completed; the initial UI check confirmed the installed menu controls.

## Activity and dashboard validation

The test command also covers direct Chrome domain sanitization, focus clipping, missing/private-state resets, tab/session changes, stale intervals, native app activity persistence and streak boundaries. Chrome uses the app's Automation permission; its script is compiled from the source without executing JavaScript in pages. See [activity setup and live-test limits](ACTIVITY-TRACKING.md). Theme and dashboard presentation changes were checked in the installed app.
