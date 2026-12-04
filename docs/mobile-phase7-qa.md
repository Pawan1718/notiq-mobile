# Phase 7 Android regression gate

Status: source changes only. No Flutter SDK or Android SDK available in the editing environment; GitHub clone unavailable (DNS). CI is not a gate; do not disable tests or report a passing build without logs.

## Local commands (Windows PowerShell, Flutter project)
```powershell
git fetch origin
git switch feat/mobile-p0-p1-unified-inbox
git pull --ff-only
flutter doctor -v
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter devices
```
Review pubspec.lock changes and commit them to the feature branch only. Do not publish debug-signed APK as production.

## Device checklist (authorized test workspace; no actual bulk sends)
- Login, logout, app resume, token expiry and 401; sign in with a second tenant and verify no old data survives.
- Inbox: all four channel filters, unread badge, mark read, history pagination, reconnect, rapid SignalR bursts, permitted assignments/mode and replies using test conversations.
- Media: attachment limits, preview, playback, microphone permission and voice typing, cancel and background transitions.
- Campaigns: drafts, filter/paging, preflight stale input, template attachment removal, schedule preview and duplicate seed. Stop before live launch. Existing CSV/manual audience edit and scheduled edit gaps remain.
- Contacts: sorting across pages, filters, editing preserves structured fields, import preview and invalidation, consent controls in a test tenant only.
- Layout: narrow screen, landscape, dark/light and large text; inspect scrolling, keyboard and overflow.
- Performance: run profile mode on real Android device, inspect frame timings and network requests during list scroll and realtime bursts. No measurements yet.
- Record exact SDK/version, device, test result, build artifact and failures. Fix analyzer/build errors before merge. No backend, database or VPS changes.
