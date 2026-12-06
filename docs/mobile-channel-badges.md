# Mobile channel badges
- Reusable ChannelAvatar and ChannelBadge in chat list, conversation header and customer details. Uses local assets for WhatsApp, Instagram DM and Messenger. Website Chat uses a globe icon. Unrecognized channels use neutral fallback; no unsupported comment channels are enabled.
- Brand glyph paths sourced from Simple Icons (https://github.com/simple-icons/simple-icons/tree/develop/icons, CC0 collection; trademark rights remain with respective brand owners). Instagram glyph uses a local gradient; Messenger uses blue. This is a channel identification treatment, not an assertion of official endorsement.
- White logo backing and theme-surface separator keep the glyph recognizable in both appearances. Badge is 20 logical pixels on a standard 48-pixel avatar, with smaller variants.
- flutter_svg 2.2.3 pinned for local rendering. Run flutter pub get to regenerate pubspec.lock; dependency resolution, actual rendering and tests require Flutter SDK. No backend changes.
