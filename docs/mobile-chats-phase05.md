# Phase 05 — Individual conversation
- Extracted ConversationPage and reusable header/message bubble widgets. Existing inbox_page.dart exports ConversationPage for source compatibility.
- Compact back/avatar/customer/channel/mode header; customer tap opens details. Overflow exposes supported customer, loaded-message search, media, assignment, mode, tags, read, pin and status actions. AI resume restricted to owner per Web. Server authorization remains authoritative.
- Neutral themed background, native message bubbles, server delivery indicators, quoted campaign/message preview, campaign text and button labels (read-only), agent/AI identification. Existing media rendering retained. No invented delivery status, no outbound quoting or mark-unread contract.
- Existing composer, send uncertainty protection, media, history and realtime retained. Loaded search does not search unloaded history. Date separators, scroll behavior and reply interactions deferred Phase 06; composer changes Phase 07.
- Tests added. Flutter analyzer/build/device and visual verification not run. No dependency, backend, database, VPS or main changes.
