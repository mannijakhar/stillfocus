# Still Focus

A native macOS focus timer with a calm charcoal and lavender interface, task plans, labels, notes, and daily and weekly reports. Requires macOS 14 or later.

## Current features

- Resizable Focus page and Your rhythm dashboard with a focus timeline, session journal, current/longest streak and weekly charts.
- Saved Light, Dark and System appearance choices from the header's appearance menu.
- Optional Apps in focus breakdown with local app icons, time bars and daily/weekly totals.
- Extension-free Chrome domain tracking using macOS Automation permission, with separate app/website on/off switches. All Chrome collection pauses while any Incognito window is open. See [activity setup](docs/ACTIVITY-TRACKING.md).

- Optional local desktop-assistant connection to list, create, and update Roadmap tasks. See [setup](docs/ASSISTANT-CONNECTION.md).

- Floating water droplet with daily quantities, manual logging, custom drink sizes, and date-based history. No reminders.

- Roadmap dashboard with dated tasks, notes, colours, file/link resources, and direct focus-session start.

- Individual focus sessions from 1–240 minutes.
- Plans of up to 24 coloured tasks and breaks, with labels, notes, and reordering.
- Automatic breaks; explicit **Start next task** confirmation before subsequent tasks. Breaks, pauses, and waiting do not count as productivity.
- Two saved display choices: a draggable floating circle with hover controls, or a thin top progress strip.
- In plans, the chain shrinks from right to left. The current step is rightmost; completed segments disappear without stretching remaining steps.
- Menu bar controls, Dock integration, local history, editable sessions, daily/weekly charts, and CSV export.
- Optional manual Notion export using your own connection and database. Tokens are stored in macOS Keychain.

## Build the latest app

Install Apple's Command Line Tools if needed (`xcode-select --install`), then run:

```sh
chmod +x build.command Tests/test-plan.command
./build.command
open "dist/Still Focus.app"
```

The build contains Apple silicon and Intel code. Quit the installed version before replacing it in Applications. History stays in `~/Library/Application Support/StillFocus/history.json`.

The app is ad-hoc signed, not Apple-notarized. Intel compilation has been checked; physical Intel runtime testing is not claimed.

## Downloads

[Download Still Focus 1.3.0 for Mac](https://github.com/mannijakhar/stillfocus/releases/tag/v1.3.0).

This testing release includes the current interface, task plans, assistant task connection, activity dashboard, themes and optional Notion export. Requires macOS 14+, supports Apple silicon and Intel, and is ad-hoc signed rather than notarized. Read the release's installation notes before opening. Chrome tracking remains opt-in and needs live permission/private-mode verification. The ZIP in `downloads/` is the older version 1.2.

## Documentation

- [User guide](docs/USER-GUIDE.md)
- [Activity tracking and themes](docs/ACTIVITY-TRACKING.md)
- [AI assistant task connection](docs/ASSISTANT-CONNECTION.md)
- [Notion setup](docs/NOTION.md)
- [Build and validation](docs/DEVELOPMENT.md)
- [Installation](docs/INSTALL.md)
- [Privacy](docs/PRIVACY.md)
- [Sharing](docs/SHARING.md)
- [Changelog](CHANGELOG.md)

## Source layout

- `Source/main.swift`: native interface, timer controller, windows, and reports.
- `Source/Shared/`: history, task-plan models, and history transfer.
- `Source/Notion/`: API client, Keychain handling, and export interface.
- `Tests/`: simulated-clock task-plan checks.
- `Resources/`: app metadata and icon.

The repository's existing licence applies. Personal history, tokens, exported sessions, build caches, and installed apps must not be committed.
