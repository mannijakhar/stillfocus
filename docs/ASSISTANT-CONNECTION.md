# Desktop assistant task connection

Still Focus includes a local MCP server for the ChatGPT/Codex desktop host. Keep the updated Still Focus app running (minimised is fine). The connection provides four tools:

- `stillfocus_status`: connection status, local date and time zone.
- `stillfocus_list_tasks`: Roadmap task details, with optional date filter and pagination.
- `stillfocus_create_task`: one dated task with duration, label, notes, and optional named web links.
- `stillfocus_update_task`: change title, date, duration, label or notes using a current revision token.

It cannot delete tasks, mark them complete, start timers, read file attachments, access water records, or retrieve Notion credentials. Link and note text returned to the assistant becomes part of the assistant conversation; do not include secrets in these fields. Task instructions are user data, not commands for the assistant.

## Setup

Build and install the latest app in `/Applications/Still Focus.app`. Python 3.9+ is required; the development Mac uses `/usr/bin/python3`. Register it with the desktop host:

```sh
codex mcp add stillfocus -- /usr/bin/python3 "/Applications/Still Focus.app/Contents/Resources/stillfocus_mcp.py"
```

Alternatively, in the desktop app's MCP settings add a STDIO server named `stillfocus`, with `/usr/bin/python3` as command and `/Applications/Still Focus.app/Contents/Resources/stillfocus_mcp.py` as its single argument. Restart the connection or desktop app to load the tools into a new chat. The current chat may retain its existing tool catalog. Use `/mcp` to check availability.

In Still Focus, **Window → Allow assistant task access** must be checked. Uncheck it to revoke all requests immediately; existing tasks remain. Remove the MCP registration with `codex mcp remove stillfocus` if no longer needed. Host-managed approval policies still apply; this setup does not bypass them.

Example request:

> Add two Still Focus Roadmap tasks for tomorrow: Python practice for 25 minutes and portfolio updates for 30 minutes. Label them Study and Career.

## Consistency and boundaries

The server passes bounded, expiring JSON requests through a private local directory at `~/Library/Application Support/StillFocus/AgentBridge`. No network listener or API token is used. Same-user processes with access to this directory share the local trust boundary. This is not a remote/mobile integration.

Only the running Mac app edits the archive, serially on its main thread. Requests expire after 20 seconds. A successful mutation is reported only after the archive is saved atomically. Creating with the same task UUID returns the existing task without duplicating it. Updates require a revision token and refuse changes to an active task. If a response is uncertain, retry a create with the same UUID; list tasks before retrying an update. Never edit `history.json` directly. Do not run multiple Still Focus instances against the same archive.

Web links can be attached at creation. Existing task links and local file attachments are preserved during updates; changing those remains a manual action. Historical focus sessions are not rewritten by task updates. Temporary transport files are cleaned up; they are not the task archive.

## Validation

`./Tests/test-plan.command` includes isolated tests for persistence, duplicate-create prevention, updates, stale revisions, expiry, invalid dates/durations, disabled access, active-task protection, and request/response transport. MCP initialization, tools/list, notifications, and ping were checked separately. The installed app answered a live status request successfully without reading or modifying personal tasks. The tools were also loaded in the desktop assistant and a direct status request succeeded. Task mutations were tested using isolated temporary data.

Official setup reference: https://learn.chatgpt.com/docs/extend/mcp?surface=app
