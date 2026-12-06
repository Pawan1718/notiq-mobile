# Chats redesign — Phase 02 navigation

- Four indexed-stack branches: Chats, Campaigns, Audience, Tools. Existing /inbox, /campaigns, /contacts and /more routes remain; /dashboard redirects to /more/dashboard.
- Chats remains the authenticated landing screen. Conversation pages use the root navigator so the shell bar is not visible and list state stays mounted. Tab selection does not reset branches.
- Badge reads the existing unread counts provider; unknown/zero counts are not presented as a positive badge. Existing foreground sync, reconnect and notification handling remain.
- Audience retains contact list, group and tag management, import and consent. No API route or permission renamed.
- Tools exposes Dashboard, templates, a read-only quick-reply directory, team, provider catalog, profile, preferences and existing workspace information/support. Unsupported AI/automation configuration and future marketing actions are not presented as working mobile features; connected-channel catalog retains its existing provider-only scope until Phase 03/11.
- No backend/database/VPS edits or new dependencies. No CI manually triggered.
- Added navigation widget tests; actual Flutter analyzer, tests, Android build and device verification remain required. Verify conversation back/scroll, tab state, badge refresh, logout and both themes locally.
