# Privacy

Mac sessions, labels, notes, intervals, settings, and task plans are stored at `~/Library/Application Support/StillFocus/history.json`. The file is not separately encrypted; it relies on your Mac's account and storage protections. Display preference is stored in user defaults.

The timer works without an account or network access. Optional Notion export sends only the completed sessions you select to the database you connect. The connection token is stored in macOS Keychain, not in source or the app download. Each person supplies their own connection. Rebuilding may cause a Keychain access prompt.

CSV exports contain personal session information. Share them intentionally. GitHub receives source and distribution files, not your local history. Uninstalling the app does not delete history or Notion rows. The separately hosted web app has separate storage and sign-in behaviour.

Water amounts and timestamps are stored locally in `water.json` beside the focus archive. The water feature makes no network requests and sends no reminders. Water records are not included in Notion uploads or focus-history exports.

When assistant task access is enabled and connected, requested Roadmap task titles, dates, durations, labels, notes and web links can be returned to your desktop assistant. They are then subject to that assistant’s data handling. The connection excludes local file attachment contents and paths, focus history, water records and Notion tokens. Disable it under Window → Allow assistant task access.

## Optional activity tracking

Two independent switches in Your rhythm control app tracking and Chrome website tracking. Both are off by default and retain the user's saved setting. Switching off stops new collection and discards in-flight samples; existing records remain until their session is deleted.

Chrome now uses macOS Automation permission, not a browser extension. The app checks Chrome is foreground, the timer is running, input is recent and every Chrome window reports normal mode before requesting the active tab URL. It rechecks window and tab identity after reading. If any Incognito window is open, all Chrome collection pauses. Errors, unavailable mode, denied permission, tab changes and slow responses discard samples. Polling is approximate and short transitions between samples can leave gaps or timing uncertainty; live validation remains required on the installed Chrome version.

The URL is transiently reduced to its HTTP(S) domain. Full URLs, query strings, titles, page content and browsing history are not persisted or logged. No JavaScript is executed in pages. Permission can be revoked under System Settings → Privacy & Security → Automation.

Native app sampling stores bundle identifiers, names and focus-clipped time spans. Apps declaring HTTP(S) handling are excluded from generic collection, so Chrome cannot be counted through a second source. Browser domain time contributes once to Chrome's app total. A minute without input, pauses and breaks prevent tracking. Very short switches may be undercounted.

Activity remains inside local session history and can appear in full history backups. It is not sent to Notion or the session CSV export. Deleting a session removes its activity. The old extension is no longer bundled or used; its collection gate is disabled during migration. Any separately installed extension can be removed from Chrome.
