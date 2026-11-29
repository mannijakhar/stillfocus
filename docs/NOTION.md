# Send sessions to Notion

This optional Mac feature sends completed sessions when you click **Send to Notion** in **Your rhythm**. It does not read edits back into Still Focus, schedule automatic uploads, or connect different devices. The timer and local history work without a connection.

## One-time setup

1. In Notion, make a private page called **Still Focus**. Add a new database table called **Sessions** inside it.
2. Set up these columns with these exact names and types:

   | Column | Notion type |
   | --- | --- |
   | Name | Title (rename the existing title column if needed) |
   | Session ID | Text |
   | Label | Text |
   | Notes | Text |
   | Started | Date |
   | Finished | Date |
   | Minutes | Number |
   | Device | Text |

3. Create an internal connection in [Notion's developer settings](https://www.notion.so/profile/integrations), for your workspace, with read, insert and update content permissions.
4. In the database's **••• → Connections / Add connections** menu, add this connection. Menu wording may vary. Access to a chat connector does not grant the installed app access.
5. Copy the original database's link. Use the database link, not its parent dashboard or a linked view. If the database has multiple data sources, copy the chosen data source's ID instead.
6. Open the new Mac build. Go to **Your rhythm → Send to Notion → Connection setup**. Paste your token into the secure token field and paste the database link. Click **Save & test**.

The token is saved in macOS Keychain on this device. Never paste it into a chat, commit it to GitHub, or include it in an app distributed to friends. Each person connects their own database. An ad-hoc signed development build may prompt for Keychain access after rebuilding.

## Sending sessions

Choose **Today**, **Date range**, or **One session**, review the selection, then click **Send**. Only completed sessions are included. A date range includes both selected dates, using each session's start day in the Mac's current time zone. A session crossing midnight is sent once with its entire focused duration. Minutes exclude pauses; Started and Finished describe the elapsed wall-clock period.

Each row uses the session's permanent Session ID. Sending it again updates the existing row, including any changes to title, label and notes. That also overwrites changes to those columns made directly in Notion. Do not edit Session ID. The Sent indicator is a local upload receipt, not a live check of Notion. Removing rows in Notion does not remove local history.

If a request fails, the batch stops and shows how many succeeded. Retry the same selection; existing rows are updated. If a create request has an uncertain result, Still Focus first looks for its Session ID and will not blindly create another row. Wait, check Notion, and retry. Use **Clear uncertain uploads** only after checking that a missing row really does not exist. Clearing this protection can allow duplicates if a request is still processing. Concurrent uploads from multiple app instances are not supported; use one instance at a time.

**Disconnect** removes the saved token and destination but leaves your local sessions, upload receipts, and Notion rows intact. Revoke the connection in Notion to remove its remote access.

## Build your dashboard

Add linked views of Sessions to the Still Focus page:

- **Today:** filter Started to today; show the sum of Minutes in the column calculation.
- **This week:** filter Started to this week; sum Minutes.
- **Calendar:** calendar view using Started.
- **Time by label:** chart grouped by Label, summing Minutes. Chart availability depends on your Notion plan.

For a calm layout, use a simple page icon, a short “Make a little room for focused work” callout, and Today above the weekly and calendar views. The app writes database rows; this first version does not automatically create the dashboard or its views.

## Validation and limits

Run the task-plan checks described in DEVELOPMENT.md for timer transitions and focused-duration accounting. Verify Notion export with your own connection and a test session, including sending the same session twice to confirm it updates the existing row. This repository does not include personal history or connection tokens.

API integration uses the supported, pinned `2025-09-03` version and data source endpoints. Very long text is rejected with a message instead of silently shortened. Internet access is required to send. Scheduled and automatic uploads are not included.

References: [Notion authorization](https://developers.notion.com/docs/authorization), [data sources](https://developers.notion.com/reference/retrieve-a-data-source), [chart limits](https://www.notion.com/help/charts).
