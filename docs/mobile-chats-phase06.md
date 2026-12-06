# Phase 06 — Chat interaction and usability
- Reverse lazy timeline starts at latest. Older pages append at the older end with stable IDs; automatic pagination near oldest after user scroll, explicit load/retry, cursor guards. Newer messages retain loaded windows; visible-anchor correction is best effort. Realtime gaps trigger explicit history recovery.
- Local date labels, initial unread boundary inferred from server unread count and known inbound rows, not exact server read cursor. No false boundary when insufficient history.
- New messages follow latest only when near bottom; while reading older history, latest button shows count of newly observed newer rows. A confirmed send requests latest. Search remains loaded-history only.
- Long-press copy existing message text; no destructive or unsupported outbound reply/retry actions. Existing ambiguous-send lock retained; explicit refresh/check/unlock guarded against double tap.
- Auto mark-read waits for fresh loaded history and visible latest/current route; one automatic initial attempt, explicit retry via menu.
- Tests added; Flutter analyzer, runtime, device, UI and scroll stress tests not executed. No new dependencies or backend changes.
