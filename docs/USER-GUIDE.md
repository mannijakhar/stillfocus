# Using Still Focus

## Individual sessions

Enter an activity, label and optional note, choose a preset or custom minutes, and select Begin focus. Pause stops counting; hiding the display alone keeps the timer running. Edit saved sessions in Your rhythm.

## Plan tasks and breaks

Select **Plan tasks & breaks** on the Focus screen. Add and reorder tasks and breaks, assign colours, and enter durations from 1–240 minutes. Task rows also accept labels and notes. Plans support up to 24 steps and must include a task.

Begin plan starts the first step and selects the top strip. Breaks start automatically after the preceding step finishes. Each subsequent task waits for **Start next task**, including adjacent tasks without a break. Waiting time does not count. The last started plan becomes the initial template for the next plan.

Each completed task saves separately. Breaks never create focus-history or Notion records. End plan saves partial focused time and cancels remaining steps. Quitting or sleeping pauses the plan. Reopening restores the current step without automatically starting it. The final summary reports focused time.

## Timer displays

Choose **Timer display** in the main window or menu bar. The preference is remembered.

- **Floating circle:** drag to move, click the centre for details, hover for pause/resume and minimise. Minimise hides it while focus continues.
- **Top progress strip:** sits below the menu bar. Hover for remaining time; click for details; right-click for controls. In a plan, upcoming steps lie to the left of the current rightmost step. Its right edge shrinks as time passes. Completed steps disappear and future segments retain their original scale. Waiting freezes the chain.

Use the menu bar to restore a hidden display. The main window's red button and Command-Q save and quit; amber minimises the main window.

## Reports and Notion

Your rhythm provides day/week reports, activity totals, and timestamped sessions. Pauses, breaks and waiting are excluded. Reports split focused intervals at local midnight. CSV export is available; optional manual Notion uploads are described in [Notion setup](NOTION.md).

Focus time measures the timer, not attention or keyboard activity. The app does not toggle macOS Focus or Do Not Disturb. Completion sounds require the app to run and depend on sound settings.

## Roadmap dashboard

Open **Roadmap** in the top navigation or from the menu bar. Focus, Roadmap, and Your rhythm share one resizable window. Drag its edges to resize; normal window size and position are saved between launches. On narrower windows the dashboard cards stack vertically. Choose a date to plan that day, then **Add task**. Each task has a title, focus duration, label, colour, notes, and optional links or attached files. Files stay in their original location; they are not copied or uploaded. If a resource is unavailable, edit the task and attach it again.

Select a task in **Your day** or the task cards to make it your next step. **Start focus** uses its details and your chosen timer display. Finish the existing session or plan before starting a different task. During focus, **Task resources** in the full timer window reopens its links and files. A finished focus session returns you to the roadmap; task completion remains manual. Use **Mark done** when the work is finished, or focus again. Completed tasks can be reopened.

The task menu offers editing, moving to today, and deletion. Deleting a task preserves saved sessions and original files. Unfinished tasks stay on their scheduled date. Roadmap data is local to this Mac; Notion export and CSV export include focus sessions, not the roadmap or its attachments. The dashboard’s focused-time metric counts session spans within the selected day, excluding pauses.

## Floating water droplet

The transparent droplet displays today's logged water quantity (ml or litres), with no surrounding box. It appears at the bottom-right above the Dock and can be dragged. It remains available while Still Focus is minimised or another app is active. Quit Still Focus to stop all its widgets.

Click the droplet to open **Water journal**. Select a drink size (or a custom 50–2,000 ml amount), then press **Log** each time you drink. **Undo last drink** removes today's latest entry. Earlier drinks keep their original amounts if you change the serving size. Use the arrows or calendar to browse earlier dates; historical views are read-only. **Back to today** restores logging controls. The floating amount always refers to today. A new local calendar day starts at zero without erasing earlier records.

Hover over the droplet and click the minus button, or right-click and choose **Hide water counter**. Restore it from Still Focus's menu bar icon or **Window → Show water counter**. The Window menu also offers **Water journal** and **Hide water counter**. Hidden state and position are remembered.

Water records are saved separately in `~/Library/Application Support/StillFocus/water.json`. There are no reminders, targets, notifications, or automatic Notion uploads. Water data is not included in focus-session exports.
