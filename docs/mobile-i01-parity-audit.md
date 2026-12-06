# I-01 — Web/API parity audit (source review)
Mobile baseline: main 1c600ba6532cc0e41a54ff4e519d20c1f9836376. Web source: Pawan1718/Notiq master, read-only. No production requests or writes.
 
## Verified source findings
| Area | Mobile source | Web/API comparison / gap |
|---|---|---|
| Navigation | core/router/app_router.dart and notiq_app_shell.dart: Dashboard default, five bottom destinations | I-02: Inbox default, no bottom navigation (latest user decision), keep all routes; Dashboard accessible from More. |
| Inbox | inbox_repository.dart: unified list, cursor history, per-channel unread counts and mark-read, search, status/mode, channel/tag filters | Web inbox.api.ts and WebhooksController.cs expose same unified paths. Mobile requests view=all; Web saved views, pinning, contact timeline, CSV export and agent analytics are not implemented in mobile repository. Group filter has no verified inbox API. |
| Replies | channel-specific reply, WhatsApp attachment upload and quick replies | Web supports internal notes, AI assist, tag/quick reply creation; mobile repo has no corresponding methods. Reply payload has no quoted-message reference; reactions/reply-to-message support needs further Web contract review. No outbound media for other channels without verified contract. |
| Collaboration | WhatsApp assignment/status/mode/tags; social assignment/status/takeover/AI resume; Website takeover/resume | Website collaboration mutations not verified; preserve current restrictions. Server authorization and tenant boundaries must remain authoritative. |
| Campaigns | campaign_repository.dart: list, detail, recipients, draft, preflight, launch, schedule preview, duplicate | Web campaigns.api.ts additionally exposes AI assist, cost summary and scheduled edit; compare action payloads and UI coverage in later phase; no live sends. |
| Contacts | contact_repository.dart: CRUD, groups/tags, import, consent list/update/bulk | Current Web audience source location not resolved; exact contract and UI parity remain unverified. |
| Branding | core/theme/notiq_theme.dart and existing branding asset | Keep violet/teal, light/dark, Material 3, existing theme; do not adopt WhatsApp brand assets/colors. |
| Reliability | README and docs/mobile-phase7-qa.md describe SignalR, session isolation, pagination | Foreground sync is present; background/terminated push has no verified registration/delivery contract. Runtime, reconnect, scrolling, accessibility and tenant isolation need device QA. |
 
## Verification and blockers
- Flutter/Dart executables absent; direct GitHub clone fails DNS. Connector supports targeted source reads/writes but no full checkout/build here.
- The project-level attached instructions are general communication MVP rules, not the mobile-specific phase sheet. Phase mapping recovered from prior planning; latest no-bottom-nav requirement takes precedence over earlier four-tab proposal.
- This is a targeted source audit, not comprehensive endpoint or runtime certification. No backend/database/production changes. No new dependencies.
- Do not mark I-01 fully verified until remaining Web contracts and authorized test tenant/device checks are complete. Keep later UI features outside I-02.
