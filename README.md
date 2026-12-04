# Notiq.Mobile — Flutter foundation

This is the mobile tenant app foundation. It consumes the existing Notiq.Api; no new backend or persistence layer is introduced.

## Prerequisites
- Flutter SDK (Dart >=3.4), Android Studio / Android SDK
- Existing Notiq.Api running, accessible from emulator/device

## Initialize native host projects

From this directory **once** after installing Flutter:

```bash
flutter create --platforms=android,ios --project-name notiq_mobile --org com.notiq .
flutter pub get
flutter analyze
flutter test
```

`flutter create` generates official Android/iOS runner files that are intentionally not hand-written here. Review generated bundle IDs/signing settings before shipping.

## Run

Android emulator (host ASP.NET API at port 5055):

```bash
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:5055
```

For physical devices use a reachable HTTPS address. Production builds strictly require HTTPS. Android's default cleartext restrictions may block the local HTTP emulator URL; prefer an HTTPS development endpoint or explicitly configure a debug-only network policy in the generated Android runner. Never enable production cleartext globally.

## Implemented foundation
- Responsive tenant login against `POST /api/auth/login`
- Validates Notiq `ApiResponse<T>` and tenant login response
- JWT/expiry/tenant stored in platform secure storage
- Authenticated Dio client, clears credentials on API 401
- Riverpod auth state, guarded GoRouter navigation
- Branded Material 3 light/dark themes
- Logout and placeholder dashboard (no mock KPIs)

## Phase 2: realtime inbox (feature branch)
- Uses the authenticated `/hubs/communication` SignalR hub with the secure session JWT.
- Listens for `conversation.message.changed`, `conversation.message.status.changed`, and `conversation.updated`.
- Invalidates the visible inbox page, and refreshes the selected conversation on matching events.
- Reconnects with bounded backoff; reloads visible data after a connection is restored.
- Closes the connection when the inbox is disposed (including route/logout transitions).
- Run `flutter pub get && flutter analyze && flutter test` and verify on an actual Android emulator/device before calling Phase 2 runtime-verified. Backend SignalR, JWT tenant authorization, and websocket/HTTPS access must be available.

## Not yet implemented
- Campaigns, notifications, billing
- Auth expiry notification while idle, session refresh (no refresh API was verified)
- Runtime validation on device and production signing

Do not hardcode tokens or credentials in source control or logs. The browser React sessionStorage approach is **not** copied into mobile.

## Mobile unified inbox and notification foundation

- Unified Inbox list/history and unread counts use existing Notiq API; per-channel mutation paths match the web client.
- Website collaboration controls without verified routes are hidden; social Human takeover uses existing takeover endpoint, AI resume uses existing owner-only endpoint.
- Foreground authenticated shell listens to existing SignalR events and refreshes the unread badge; a generic in-app alert is shown for increased unread totals outside Inbox. No customer content is used in alerts.
- Background/terminated push delivery is NOT implemented. No verified FCM/APNs registration or delivery contract was identified; do not embed sender credentials or invent a registration endpoint. Backend must remain unchanged under the current scope.
- Before release: verify on device with authorized test tenants and each connected channel, including Website mark-read on deployed API, history pagination, stale/reconnect behavior, auth/logout and cross-tenant access. No live messaging or deployment performed by this change.

## Phase 3 — Inbox media (initial implementation)

WhatsApp replies support existing upload endpoint and verified JPG/JPEG/PNG (5 MiB), MP4/MP3/OGG (16 MiB), PDF/DOCX (24 MiB mobile cap to allow multipart overhead). Audio cannot include a caption. Incoming attachment metadata is rendered for all channels; image preview and external video/audio/document opening require explicit confirmation and HTTPS URLs, without bearer tokens. No unverified outbound media APIs are enabled on other channels. Microphone recording and inline playback are not yet implemented. Resolve the added url_launcher dependency and regenerate the lockfile with Flutter; analyzer/build/device tests remain pending.

## Phase 3 — Web parity correction

Verified against Notiq Web ConversationThread: attachment categories Document, Photos and videos, Audio file; inline audio/video controls; media gallery of loaded history; microphone is voice typing (speech-to-text), not audio recording. Android microphone permission is requested through speech recognition on explicit activation; dictated text remains an editable draft and is never auto-sent. No direct voice recorder is introduced. Playback requires explicit play and HTTPS; no auth tokens supplied. Resolve speech_to_text, just_audio, video_player and url_launcher and run analyzer/tests/device verification. iOS host setup remains out of scope. Commerce catalogue, quick notes and other workspace tools are separate existing web features not covered by this media pass.

## Phase 4 — Campaigns and Contacts stabilization (first pass)

Web contracts used: campaigns.api.ts / campaigns.types.ts and audience.api.ts / audience.types.ts. Campaign status and channel filters and recipient status/search now query the server, not only the loaded page. Draft attachment editing preserves or explicitly clears attachment metadata and channel changes reset incompatible selections. Contacts use server group/tag/inactive filters; stale pagination generations are guarded; contact edits preserve structured names, notes and legacy tags and accept any existing Web address type. Import preview is reset after edits, group assignment and consent mode are explicit, and repeat confirm is disabled after success. Further Web parity (campaign preflight, direct launch, advanced scheduling, duplicate seed, contact consent management, file import and group/tag management) remains pending. No backend changes, live sends or imports, build or device tests performed.

## Phase 5 — Profile, authentication and session parity

Existing Web session fields name/email/role and tenant ID are retained in an encrypted single session record. Old three-key sessions require one fresh sign-in; no passwords are saved. Added read-only profile and forgot-password email request; the emailed HTTPS link continues on existing Web reset page. Session expiry checked while active and on resume; sign-out/unauthorized reset navigation and close the prior HTTP client, with token-matched 401 clearing and realtime token binding. No refresh token, invented profile mutation, or backend changes. Device storage, session transitions, and QA remain unverified.

## Phase 6 — UI consistency (Flutter only)

Matched default Notiq React globals.css light/dark application surfaces, primary and accent colours, geometry and brand mark. Dark primary controls use dark foreground for mobile contrast; system font remains the existing Flutter fallback, no font package added. Shared component styles cover dialogs, sheets, menus, buttons, progress, cards and list tiles. Standardized core load/error/empty states, campaign status chips, narrow navigation labels, chat bubble palette and composer layout; kept existing actions and routes. Dashboard metric grid adapts to width/text scaling. No new palette, business features, APIs or backend changes. Visual QA on Android, dark/light, large text and narrow screens remains required.

## Phase 7 — source stabilization and regression preparation

Session-dependent repositories now watch the current API client, which is closed on epoch change; authenticated requests reject stale token/client reuse. Sign-out blocks sign-in until storage cleanup finishes. Inbox list/history and navigation unread refreshes coalesce realtime bursts in 250 ms windows. Contact pagination preserves first-page ordering; campaign enum parsing accepts numeric and string Web values and template attachments no longer fall back to stale custom media; pasted import is capped at the existing Web limit. Regression tests are added but not run in this environment. Flutter/Dart/Android SDK unavailable; GitHub clone failed DNS. No build, APK, device tests or performance measurements claimed. CI unchanged. See docs/mobile-phase7-qa.md for local validation.
