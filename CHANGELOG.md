# Changelog

## 1.3.0 — Mac testing release

Downloadable universal Mac build including task plans, Roadmap, the local AI assistant connection, water journal, redesigned Focus/Your rhythm pages, streaks, optional native-app and direct Chrome tracking, and Light/Dark/System themes. Ad-hoc signed, not notarized. Chrome live privacy validation and physical Intel testing remain pending.


## Current source — task plans and timer displays

- Refreshed Mac interface with charcoal/lavender styling and bottom navigation.
- Floating circle with hover controls and optional top progress strip.
- Coloured task/break plans with automatic breaks and explicit next-task confirmation.
- Right-to-left shrinking chain with completed segments removed.
- Separate task history; breaks, waiting and pauses excluded from productivity.
- Saved plan recovery and simulated-clock regression checks.
- Optional Notion export with per-user setup and Keychain token storage.
- Shared models and universal build support.

The bundled version 1.2 download remains an older release. These changes are source-only until a new binary release is packaged.

## 1.2 — Original sharing build

Native main window and separate floating timer, menu bar/Dock integration, local labels/notes/reports, CSV export, universal build and installation guides.

## Roadmap dashboard

- Added daily planning dashboard, date selection, editable task cards and manual completion.
- Added named web links and local file bookmarks, plus resource access during focus.
- Preserved older histories and associated focus sessions with their roadmap tasks.
- Added roadmap persistence, session guard, completion and deletion regression checks.

## Unified window

- Focus, Roadmap and Your rhythm now share top navigation in one resizable window.
- Dashboard cards stack at narrower widths; the focus timer remains centred.
- Added native window-frame persistence.

## Water journal

- Added a transparent, draggable desktop droplet showing today’s water quantity.
- Added manual logging, preset/custom drink sizes, undo and date-based history.
- Added hide/show controls, remembered visibility/position, and local water storage.
- Validated persistence, totals, midnight rollover, undo and corrupt-file protection with temporary data.

## Assistant task connection

- Added a local MCP connection for Roadmap task reads, creates and updates.
- Added app-owned saving, expiring requests, duplicate prevention, revision checks and access toggle.
- Bundled the Python stdio server and added isolated bridge regression checks.

## Responsive Focus page

- Added the requested heading, large numeric timer, original arch illustration and collapsible session details.
- Preserved task plans, floating timer choices, resources and water journal.
- Added current/longest streak from completed non-empty sessions, counted on their completion day in the current time zone.
- Main window supports native full screen and a minimum half-display width, recalculated between displays.
- Universal build and isolated regression checks passed, including DST, duplicate-day and unfinished-session streak cases.
- App/browser activity collection is not implemented in this build.

## Chrome browser activity (setup required)

- Added opt-in domain activity under Your rhythm, using existing day/week navigation.
- Added unpacked Chrome extension with Incognito prohibited, domain-only native messaging and a per-user host installer.
- Added focus-span intersection, foreground/idle gates, bounded messages, duplicate interval protection and conservative transition gaps.
- Existing history remains compatible; no browser activity is uploaded to Notion.
- Automated extension privacy checks, host validation and app regression suite pass. Live extension installation and browser end-to-end checks remain pending.
- Safari requires full Xcode and a packaged Safari extension; this build does not track Safari.

## Your rhythm dashboard

- Replaced the fixed-height report with a responsive dashboard, bordered lavender cards, focus timeline, Chrome domain totals, label breakdown, current/longest streak and weekly chart.
- Preserved date navigation, session editing, CSV and Notion actions; removed Safari from the interface.
- Used real focus spans and domain records; label breakdown is explicitly distinguished from automatic app tracking.
- Weekly bars now use the calendar week containing the selected date.

## Apps in focus

- Added automatic foreground native-app timing during focus sessions, with local app icons and coloured time bars.
- Added an independent opt-in app-tracking toggle. Chrome totals use only verified extension intervals; other HTTP(S)-handling apps are excluded from generic sampling.
- Paused/break/idle periods, app switches and stale samples are discarded; accepted intervals are clipped to actual focus spans.
- Stored optional activity on sessions for backwards-compatible history; day/week totals include Chrome only once.
- Isolated timing/persistence cases and existing regressions passed. Live app recording still needs a user-enabled focus session.

## Direct Chrome connection

- Replaced the extension transport with macOS Automation and a Connect Chrome button.
- Kept separate app and Chrome tracking switches, status feedback and existing domain history.
- Checks normal window mode before URL access, verifies window/tab identity again, and pauses all Chrome collection while any Incognito window is open.
- Rejects stale responses and in-flight results after tracking, foreground or timer state changes.
- Old extension is no longer bundled; its collection gate is disabled.
- Domain sanitization and sampler boundary tests pass; live macOS permission/private-mode testing remains pending.

## Dashboard spacing and appearance

- Removed the separate privacy card; Activity tracking takes its place in the sidebar.
- Moved Session journal into the main content column, directly after the activity cards so sidebar height cannot create a gap above it.
- Added a saved Light/Dark/System appearance menu next to navigation, with adaptive backgrounds, text and chart accents.
- Universal build passed. Light-mode Focus and Your rhythm were visually inspected in the installed app.
