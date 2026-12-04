# Privacy

Mac sessions, labels, notes, intervals, settings, and task plans are stored at `~/Library/Application Support/StillFocus/history.json`. The file is not separately encrypted; it relies on your Mac's account and storage protections. Display preference is stored in user defaults.

The timer works without an account or network access. Optional Notion export sends only the completed sessions you select to the database you connect. The connection token is stored in macOS Keychain, not in source or the app download. Each person supplies their own connection. Rebuilding may cause a Keychain access prompt.

CSV exports contain personal session information. Share them intentionally. GitHub receives source and distribution files, not your local history. Uninstalling the app does not delete history or Notion rows. The separately hosted web app has separate storage and sign-in behaviour.

Water amounts and timestamps are stored locally in `water.json` beside the focus archive. The water feature makes no network requests and sends no reminders. Water records are not included in Notion uploads or focus-history exports.
