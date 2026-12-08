# Activity tracking and appearance

## Your rhythm

The dashboard shows real session data: focus time, tracked activity, session count, focus timeline by label, Apps in focus, Chrome domains, streaks, weekly totals and the session journal. Choose Day or Week and use the date arrows for previous periods. Streaks count days with a completed non-empty session, attributed to the completion day in the Mac's current time zone. Today does not break yesterday's streak until the day ends.

## Turn tracking on or off

In Your rhythm → Activity tracking, use the independent **Track apps during focus** and **Track Chrome websites** switches. They are off by default. Switching off stops new collection; existing records remain. Old sessions cannot be retroactively populated with app or browser data.

For Chrome, open Chrome and click **Connect Chrome**. Allow Still Focus in the macOS Automation prompt, then enable website tracking and start a focus session. If permission is denied, check System Settings → Privacy & Security → Automation. No extension, page JavaScript permission or browser history access is required. Ad-hoc development updates can cause macOS to ask for permission again.

The tracker checks window mode before requesting the active URL and discards readings that change window/tab identity, fail or take too long. All Chrome tracking pauses while any Incognito window is open. Only HTTP(S) domains are retained, not URL paths, queries, titles or contents. Safari and other browsers are not supported. Apps registering HTTP(S) schemes are conservatively excluded from generic app tracking; this may exclude some non-browser apps too.

Time is sampled approximately once per second and clipped to focus spans. App/tab transitions can leave gaps. Idle time after one minute, pauses, breaks and unavailable readings are excluded. Browser time contributes once to Chrome's app total and never increases focus timer time.

A previous Still Focus Activity extension is no longer needed and can be removed from Chrome. The app no longer bundles or consumes its transport and disables its collection gate on launch.

## Appearance

Click the half-filled circle beside the top navigation to choose **Light**, **Dark** or **System**. The choice persists across launches. The dashboard stacks at narrower widths; its session journal follows the main activity cards independently of sidebar height.

## Validation limits

Universal compilation, script syntax validation and automated timing/privacy-state tests passed. The installed dashboard and Light theme have been visually checked. Direct Chrome recording, the actual macOS permission prompt, rapid tab/window changes and Incognito behaviour still require end-to-end testing with the installed Chrome version. Do not interpret mocked tests as completed live privacy verification.
