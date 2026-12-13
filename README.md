# Still Focus

A native macOS focus timer with a calm charcoal and lavender interface, task plans, labels, notes, and daily and weekly reports. Requires macOS 14 or later.

## Highlights

- **Focus your way:** custom timers, automatic breaks, and a floating circle or slim progress strip.
- **Plan your day:** Roadmap tasks with notes, links and resources, ready to start a focus session.
- **See your progress:** daily and weekly reports, streaks, and optional app and Chrome activity tracking.
- **Connect your workflow:** send sessions to your own Notion database or let a connected desktop assistant manage tasks.

Choose a light, dark or system theme. Activity tracking is optional; see [setup and privacy details](docs/ACTIVITY-TRACKING.md).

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
