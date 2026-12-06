# Phase 03 — Chats main screen

- Search is in the header, expands only when requested, uses 350 ms debounce and existing server conversation search. Closing clears search. Search FAB removed; New Chat remains Phase 04.
- Channel discovery uses existing provider, website-widget and social account/subscription GET endpoints; only confirmed connected channels are selectable. Owner-only social checks; owner/admin website checks. Agents retain authorized unified inbox access, but restricted connection metadata cannot be discovered. No inference from historical messages or unread counts. Single/zero confirmed channels hide the row, and the all-inbox scope remains server-authorized. Explicit Refresh rechecks configuration; realtime events refresh unread counts without repeating discovery.
- All / Unread / Assigned to Me / Resolved use server filters, combined with channel, search and optional tag/advanced filters. Assigned to Me uses server-authenticated view=mine; no client user ID. Favourites/Groups and unavailable actions hidden. Tag filtering remains.
- Tests added for role gates, provider status, single/multi-channel layout and filter selection. Analyzer, actual Flutter rendering, Android build and live test tenant checks are outstanding.
- No API, backend, database, dependencies or VPS edits. No merge.
