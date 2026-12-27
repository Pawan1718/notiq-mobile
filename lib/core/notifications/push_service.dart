import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../auth/auth_controller.dart';
import '../router/app_router.dart';
import 'inbox_notification_presentation.dart';
import 'inbox_notification_avatar.dart';
import '../../features/inbox/inbox_repository.dart';
import '../../features/inbox/inbox_models.dart';

final pushServiceProvider = Provider<PushService>((ref) {
  final service = PushService(ref);
  ref.onDispose(service.dispose);
  return service;
});

/// Firebase tokens are scoped to the authenticated installation, never to a
/// supplied tenant/user ID. Only the backend determines ownership.
class PushService {
  PushService(this.ref);
  final Ref ref;
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _deviceKey = 'notiq.fcm.installation.v1';
  static const _markReadAction = 'notiq.mark_conversation_read';
  static const _androidChannelId = 'notiq_push_channel';
  static const _androidChannelName = 'Notiq Notifications';
  static const _androidChannelDescription =
      'Incoming Shared Inbox messages and campaign completion alerts.';
  static const int _maxSeenMessageIds = 50;

  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _tapSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  Timer? _retryTimer;

  String? _registeredToken;
  int? _registeredEpoch;
  Future<void>? _registering;
  bool _started = false;
  bool _localNotificationsReady = false;
  final List<String> _recentMessageIds = <String>[];
  // Foreground-only previews: bounded and cleared on sign-out. No message
  // content is written to persistent storage.
  final Map<String, List<Message>> _recentConversationMessages = {};
  final Map<String, Uint8List> _senderInitialAvatars = {};
  final Set<int> _pendingReadActions = <int>{};

  Future<String> _installationId() async {
    final existing = await _storage.read(key: _deviceKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final id =
        base64UrlEncode(List<int>.generate(24, (_) => random.nextInt(256)))
            .replaceAll('=', '');
    await _storage.write(key: _deviceKey, value: id);
    return id;
  }

  Future<void> _initLocalNotifications() async {
    if (_localNotificationsReady) return;
    try {
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);
      await _localNotifications.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload == null || payload.isEmpty) return;
          try {
            final decoded = jsonDecode(payload);
            final data = decoded is Map<String, dynamic>
                ? decoded : decoded is Map
                    ? Map<String, dynamic>.from(decoded) : null;
            if (data == null) return;
            if (response.actionId == _markReadAction) {
              // This action brings the UI to the main isolate. Never mutate
              // a workspace while signed out or in a background isolate.
              unawaited(_markConversationRead(data));
            } else if (response.actionId == null ||
                response.actionId!.isEmpty) {
              _openData(data);
            }
          } catch (_) {}
        },
      );
      const channel = AndroidNotificationChannel(
        _androidChannelId,
        _androidChannelName,
        description: _androidChannelDescription,
        importance: Importance.high,
      );
      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(channel);
      _localNotificationsReady = true;
    } catch (_) {
      // Local notification initialization failure must not break app startup.
    }
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await _initLocalNotifications();
    _tokenSubscription = _messaging.onTokenRefresh.listen((_) {
      _registeredToken = null;
      unawaited(register());
    });
    _tapSubscription = FirebaseMessaging.onMessageOpenedApp.listen(_open);
    _foregroundSubscription =
        FirebaseMessaging.onMessage.listen(_onForegroundMessage);
    try {
      final initial = await _messaging.getInitialMessage();
      if (initial != null) _open(initial);
    } catch (_) {}
    if (ref.read(authProvider).valueOrNull == true) {
      unawaited(register());
    }
  }

  Future<void> register() {
    final inFlight = _registering;
    if (inFlight != null) return inFlight;
    final future = _doRegister().whenComplete(() {
      _registering = null;
    });
    _registering = future;
    return future;
  }

  Future<void> _doRegister() async {
    if (ref.read(authProvider).valueOrNull != true) return;
    final epoch = ref.read(sessionEpochProvider);
    _retryTimer?.cancel();
    try {
      final permission = await _messaging.requestPermission();
      if (permission.authorizationStatus != AuthorizationStatus.authorized &&
          permission.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }
      final token = await _messaging.getToken();
      if (token == null || token.isEmpty) return;
      if (_registeredToken == token && _registeredEpoch == epoch) return;
      final deviceId = await _installationId();
      // Use the authenticated HTTP client. Device token endpoints return a
      // minimal {success:true} rather than the normal ApiResponse<T> wrapper.
      final result = await ref.read(apiClientProvider).dio.post<Object?>(
        '/api/mobile/device-tokens/register',
        data: {'deviceId': deviceId, 'fcmToken': token, 'platform': 'android'},
      );
      if (result.statusCode != 200 ||
          result.data is! Map ||
          (result.data as Map)['success'] != true) {
        throw StateError('Device push registration rejected.');
      }
      _registeredToken = token;
      _registeredEpoch = epoch;
    } catch (_) {
      // Never break login or app startup when Firebase or network is unavailable.
      // Schedule a single bounded retry if the user is still authenticated.
      if (ref.read(authProvider).valueOrNull == true) {
        _retryTimer = Timer(const Duration(seconds: 30), () {
          if (ref.read(authProvider).valueOrNull == true) {
            unawaited(register());
          }
        });
      }
    }
  }

  Future<void> unregister() async {
    // Must run BEFORE clearing or revoking the authenticated session.
    _retryTimer?.cancel();
    _registeredToken = null;
    _registeredEpoch = null;
    _recentMessageIds.clear();
    _recentConversationMessages.clear();
    _senderInitialAvatars.clear();
    _pendingReadActions.clear();
    String? id;
    try {
      id = await _storage.read(key: _deviceKey);
    } catch (_) {}
    if (id == null || id.isEmpty) return;
    try {
      await ref.read(apiClientProvider).dio.post<Object?>(
        '/api/mobile/device-tokens/unregister',
        data: {'deviceId': id},
      ).timeout(const Duration(seconds: 3));
    } catch (_) {
      // Sign-out must never be blocked by a notification endpoint.
    }
  }

  Future<void> _onForegroundMessage(RemoteMessage message) async {
    if (ref.read(authProvider).valueOrNull != true) return;
    if (!_localNotificationsReady) return;
    // Respect existing device alert preference. Secure-storage failure must
    // never accidentally reveal previews when user opted out.
    bool hiddenPreview = true;
    try {
      if (await _storage.read(key: 'notiq.mobile.foregroundAlerts') == 'false') {
        return;
      }
      hiddenPreview =
          await _storage.read(key: 'notiq.mobile.hideForegroundPreviews') == 'true';
    } catch (_) {
      // Fail closed for sensitive content if privacy preference can't load.
    }
    if (ref.read(authProvider).valueOrNull != true) return;
    final messageId = message.messageId;
    if (messageId != null && messageId.isNotEmpty) {
      if (_recentMessageIds.contains(messageId)) return;
      _recentMessageIds.add(messageId);
      if (_recentMessageIds.length > _maxSeenMessageIds) {
        _recentMessageIds.removeAt(0);
      }
    }
    final title =
        message.notification?.title ?? message.data['title']?.toString();
    final body =
        message.notification?.body ?? message.data['body']?.toString();
    if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) {
      return;
    }
    final conversationKey =
        InboxNotificationPresentation.conversationKey(message.data);
    final isConversation = conversationKey != null;
    final channel = (title ?? '').split(' · ').last;
    final knownChannel = const ['WhatsApp', 'Instagram', 'Messenger', 'Website Chat']
        .contains(channel) ? channel : 'Inbox';
    final displayTitle = isConversation && hiddenPreview
        ? 'Notiq · $knownChannel' : title;
    final displayBody = isConversation && hiddenPreview
        ? 'New message · Open Notiq to view' : body;
    final notificationId = conversationKey == null
        ? (messageId != null && messageId.isNotEmpty
            ? messageId.hashCode & 0x7fffffff
            : DateTime.now().millisecondsSinceEpoch & 0x7fffffff)
        : InboxNotificationPresentation.stableId(conversationKey);

    StyleInformation style = BigTextStyleInformation(displayBody ?? '');
    Uint8List? avatarBytes;
    if (conversationKey != null && !hiddenPreview) {
      final sender = (title ?? '').split(' · ').first.trim();
      final senderLabel = sender.isEmpty ? 'Customer' : sender;
      avatarBytes = _senderInitialAvatars[senderLabel];
      if (avatarBytes == null) {
        try {
          avatarBytes = await InboxNotificationAvatar.render(senderLabel);
          if (avatarBytes != null) {
            if (_senderInitialAvatars.length >= InboxNotificationPresentation.maxTrackedConversations) {
              _senderInitialAvatars.remove(_senderInitialAvatars.keys.first);
            }
            _senderInitialAvatars[senderLabel] = avatarBytes;
          }
        } catch (_) {
          // Avatar rendering is optional and cannot block push delivery.
        }
      }
      final person = Person(
        name: senderLabel,
        icon: avatarBytes == null ? null : ByteArrayAndroidIcon(avatarBytes),
      );
      // LRU bounds keep previews from growing indefinitely during long sessions.
      if (!_recentConversationMessages.containsKey(conversationKey) &&
          _recentConversationMessages.length >= InboxNotificationPresentation.maxTrackedConversations) {
        _recentConversationMessages.remove(_recentConversationMessages.keys.first);
      }
      final messages = _recentConversationMessages.putIfAbsent(conversationKey, () => <Message>[]);
      messages.add(Message(body ?? 'New message', DateTime.now(), person));
      if (messages.length > InboxNotificationPresentation.maxConversationMessages) messages.removeAt(0);
      style = MessagingStyleInformation(
        const Person(name: 'You'),
        conversationTitle: title,
        groupConversation: false,
        messages: List<Message>.of(messages),
      );
    }
    try {
      await _localNotifications.show(
        id: notificationId,
        title: displayTitle,
        body: displayBody,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _androidChannelId,
            _androidChannelName,
            channelDescription: _androidChannelDescription,
            importance: Importance.high,
            priority: Priority.high,
            icon: isConversation ? InboxNotificationPresentation.channelIcon(title) : null,
            largeIcon: avatarBytes == null ? null : ByteArrayAndroidBitmap(avatarBytes),
            category: conversationKey == null
                ? AndroidNotificationCategory.status
                : AndroidNotificationCategory.message,
            groupKey: conversationKey == null ? null : 'notiq-inbox-conversations',
            tag: conversationKey,
            // Android hides sensitive text on a secure lock screen when the
            // OS/user privacy policy requires it.
            visibility: NotificationVisibility.private,
            actions: conversationKey == null ? null : const [
              AndroidNotificationAction(
                _markReadAction, 'Mark as read',
                showsUserInterface: true,
                cancelNotification: false,
              ),
            ],
            styleInformation: style,
          ),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (_) {}
  }

  Future<void> _markConversationRead(Map<String, dynamic> data) async {
    if (ref.read(authProvider).valueOrNull != true) return;
    if (data['entityName']?.toString().toLowerCase() != 'conversation') return;
    final id = int.tryParse(data['entityId']?.toString() ?? '');
    if (id == null || id <= 0 || !_pendingReadActions.add(id)) return;
    final epoch = ref.read(sessionEpochProvider);
    try {
      // Never use a channel supplied by an untrusted notification payload.
      // Resolve the authorized record and actual channel first.
      final repo = ref.read(inboxRepositoryProvider);
      final conversation = await repo.findConversationById(id);
      if (conversation == null || conversation.id != id ||
          !InboxChannel.supported.contains(conversation.channel) ||
          ref.read(sessionEpochProvider) != epoch ||
          ref.read(authProvider).valueOrNull != true) {
        return;
      }
      await repo.markRead(id, channel: conversation.channel);
      if (ref.read(sessionEpochProvider) != epoch ||
          ref.read(authProvider).valueOrNull != true) return;
      ref.invalidate(inboxUnreadCountsProvider);
      ref.invalidate(inboxPageProvider(1));
      // Only dismiss after the server confirms success; otherwise preserve
      // the notification so the user can retry from the Inbox.
      final key = InboxNotificationPresentation.conversationKey(data);
      if (key != null) {
        try {
          await _localNotifications.cancel(
            id: InboxNotificationPresentation.stableId(key),
            tag: key,
          );
        } catch (_) {}
        _recentConversationMessages.remove(key);
      }
    } catch (_) {
      // A failed/unauthorized request must never be represented as read.
    } finally {
      _pendingReadActions.remove(id);
    }
  }

  void _open(RemoteMessage message) {
    _openData(message.data);
  }

  void _openData(Map<String, dynamic> data) {
    if (ref.read(authProvider).valueOrNull != true) return;
    final entity = data['entityName']?.toString().toLowerCase();
    final entityId = int.tryParse(data['entityId']?.toString() ?? '');
    if (entity == 'conversation') {
      if (entityId != null && entityId > 0) {
        ref.read(routerProvider).go('/inbox/conversation/$entityId');
      } else {
        ref.read(routerProvider).go('/inbox');
      }
    } else if (entity == 'communicationcampaign') {
      if (entityId != null && entityId > 0) {
        ref.read(routerProvider).go('/campaigns/$entityId');
      } else {
        ref.read(routerProvider).go('/campaigns');
      }
    }
  }

  void dispose() {
    _retryTimer?.cancel();
    unawaited(_tokenSubscription?.cancel());
    unawaited(_tapSubscription?.cancel());
    unawaited(_foregroundSubscription?.cancel());
  }
}
