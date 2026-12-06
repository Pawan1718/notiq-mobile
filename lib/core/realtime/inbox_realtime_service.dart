import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:signalr_netcore/signalr_client.dart';

import '../api/api_config.dart';
import '../auth/auth_controller.dart';
import '../auth/secure_session_store.dart';

enum InboxConnectionState { connecting, connected, reconnecting, disconnected }

/// Short-lived duplicate suppression; never permanently drop a legitimate
/// repeated status or collaboration change. Clear after reconnection.
class InboxEventDeduplicator {
  InboxEventDeduplicator({this.ttl = const Duration(seconds: 2), this.capacity = 512});
  final Duration ttl;
  final int capacity;
  final _seen = <String, DateTime>{};

  bool accept(String key, {DateTime? now}) {
    final time = now ?? DateTime.now();
    _seen.removeWhere((_, value) => time.difference(value) >= ttl);
    if (_seen.containsKey(key)) return false;
    _seen[key] = time;
    while (_seen.length > capacity) { _seen.remove(_seen.keys.first); }
    return true;
  }
  void clear() => _seen.clear();
}

/// Tenant-scoped notifications; content is never logged.
class InboxRealtimeEvent {
  const InboxRealtimeEvent(this.conversationId, {this.state = InboxConnectionState.connected, this.requiresSync = true, this.updatedConversation, this.messageId, this.messageStatus, this.typing, this.botTyping = false, this.messageChanged = false});

  /// Null means the connection was restored and all visible data must be synced.
  final int? conversationId;
  final InboxConnectionState state;
  final bool requiresSync;
  final Map<String, dynamic>? updatedConversation;
  final int? messageId;
  final Object? messageStatus;
  final bool? typing;
  final bool botTyping, messageChanged;
  bool get affectsUnread => requiresSync && (conversationId == null || messageChanged || updatedConversation != null);
}

final inboxRealtimeServiceProvider = Provider.autoDispose<InboxRealtimeService>((ref) {
  ref.watch(sessionEpochProvider);
  final service = InboxRealtimeService(ref.read(sessionStoreProvider));
  ref.onDispose(service.dispose);
  return service;
});

final inboxRealtimeProvider = StreamProvider.autoDispose<InboxRealtimeEvent>((ref) {
  final service = ref.watch(inboxRealtimeServiceProvider);
  // Attach the stream listener before starting the connection.
  unawaited(Future<void>.microtask(service.start));
  return service.events;
});

class InboxRealtimeService {
  InboxRealtimeService(this._session);

  final SecureSessionStore _session;
  final _events = StreamController<InboxRealtimeEvent>.broadcast();
  HubConnection? _connection;
  Timer? _retry;
  Timer? _fallback;
  final _dedupe = InboxEventDeduplicator();
  final _random = Random();
  bool _foreground = true;
  int? _typingConversation;
  Future<void> _typingQueue = Future.value();
  bool _disposed = false;
  bool _starting = false;
  int _retryCount = 0;
  InboxConnectionState _state = InboxConnectionState.connecting;

  void resume() {
    if (_disposed) return;
    _foreground = true;
    _dedupe.clear();
    _emit(null); // Refresh REST data even if the hub is still reconnecting.
    _updateFallback();
    if (_connection == null || _connection!.state == HubConnectionState.Disconnected) {
      _retry?.cancel();
      _retry = null;
      unawaited(start());
    }
  }

  void suspend() {
    if (_disposed) return;
    _foreground = false;
    stopTyping();
    _retry?.cancel(); _retry = null;
    _fallback?.cancel(); _fallback = null;
  }

  void _updateFallback() {
    if (_disposed || !_foreground || _state == InboxConnectionState.connected) {
      _fallback?.cancel(); _fallback = null;
      return;
    }
    _fallback ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (!_disposed && _foreground && _state != InboxConnectionState.connected) _emit(null);
    });
  }

  void setTyping(int id, bool value) {
    if (_disposed || id <= 0) return;
    if (value) {
      if (!_foreground || _connection?.state != HubConnectionState.Connected) return;
      if (_typingConversation != null && _typingConversation != id) stopTyping();
      _typingConversation = id;
    } else {
      if (_typingConversation != id) return;
      _typingConversation = null;
    }
    final connection = _connection;
    _typingQueue = _typingQueue.then((_) async {
      if (_disposed || connection == null || connection.state != HubConnectionState.Connected) return;
      if (value && (!_foreground || _typingConversation != id)) return;
      try {
        await connection.invoke('SetConversationTyping', args: <Object>[id, value]);
      } catch (_) { /* Typing is best-effort, never blocks sending. */ }
    });
  }

  void stopTyping() {
    final id = _typingConversation;
    if (id != null) setTyping(id, false);
  }

  Stream<InboxRealtimeEvent> get events => _events.stream;

  Future<void> start() async {
    if (_disposed || _starting || !_foreground) return;
    _starting = true;
    try {
      final token = await _session.readValidToken();
      if (_disposed) return;
      if (token == null) { _setState(InboxConnectionState.disconnected); return; }
      final connection = _connection ??= _buildConnection(token);
      if (connection.state == HubConnectionState.Disconnected) {
        _setState(_retryCount == 0 ? InboxConnectionState.connecting : InboxConnectionState.reconnecting);
        await connection.start();
      }
      if (_disposed) {
        await connection.stop();
        return;
      }
      if (connection.state != HubConnectionState.Connected) return;
      _retryCount = 0;
      _retry?.cancel();
      _retry = null;
      _state = InboxConnectionState.connected;
      _dedupe.clear();
      _updateFallback();
      _emit(null); // Catch notifications missed during connection downtime.
    } catch (_) {
      _setState(InboxConnectionState.disconnected);
      _scheduleRetry();
    } finally {
      _starting = false;
    }
  }

  HubConnection _buildConnection(String originalToken) {
    final url =
        '${ApiConfig.baseUrl.replaceFirst(RegExp(r"/+$"), "")}/hubs/communication';
    final connection = HubConnectionBuilder()
        .withUrl(url,
            options: HttpConnectionOptions(
              accessTokenFactory: () async {
                if (_disposed || await _session.readValidToken() != originalToken) return '';
                return originalToken;
              },
            ))
        .withAutomaticReconnect(retryDelays: [0, 2000, 10000, 30000]).build();

    for (final name in [
      'conversation.message.changed',
      'conversation.message.status.changed',
      'conversation.updated',
      'conversation.typing',
      'conversation.bot.typing',
    ]) {
      connection.on(name, (arguments) {
        if (_disposed || !_foreground || arguments == null || arguments.isEmpty) return;
        final payload = arguments.first;
        if (payload is! Map) return;
        final idValue = payload['conversationId'] ?? payload['ConversationId'];
        final id = idValue is num ? idValue.toInt() : int.tryParse('$idValue');
        if (id == null || id <= 0) return;
        final normalized = {for (final e in payload.entries) e.key.toString().toLowerCase(): e.value};
        if (name == 'conversation.typing' || name == 'conversation.bot.typing') {
          final typing = normalized['typing'];
          if (typing is bool && !_events.isClosed) {
            _events.add(InboxRealtimeEvent(id, state: _state, requiresSync: false,
              typing: typing, botTyping: name == 'conversation.bot.typing'));
          }
          return;
        }
        // Dedup only identical payloads within a short window; REST remains authoritative.
        final keys = normalized.keys.toList()..sort();
        final fingerprint = '$name:${jsonEncode({for (final key in keys) key: normalized[key]})}';
        if (!_dedupe.accept(fingerprint)) return;
        final messageIdValue = payload['messageId'] ?? payload['MessageId'];
        final messageId = int.tryParse('$messageIdValue');
        _emit(id,
          updatedConversation: name == 'conversation.updated' ? Map<String, dynamic>.from(payload) : null,
          messageId: messageId,
          messageChanged: name == 'conversation.message.changed',
          messageStatus: name == 'conversation.message.status.changed' ? payload['status'] ?? payload['Status'] : null,
        );
      });
    }
    connection.onreconnecting(({error}) {
      if (!_disposed) _setState(InboxConnectionState.reconnecting);
    });
    connection.onreconnected(({connectionId}) {
      if (_disposed) return;
      _retryCount = 0;
      _retry?.cancel();
      _retry = null;
      _state = InboxConnectionState.connected;
      _dedupe.clear();
      _updateFallback();
      _emit(null);
    });
    connection.onclose(({error}) {
      if (!_disposed) { _setState(InboxConnectionState.disconnected); _scheduleRetry(); }
    });
    return connection;
  }

  void _setState(InboxConnectionState state) {
    _state = state;
    if (state != InboxConnectionState.connected) _typingConversation = null;
    _updateFallback();
    if (!_disposed && !_events.isClosed) {
      _events.add(InboxRealtimeEvent(null, state: state, requiresSync: false));
    }
  }

  void _emit(int? id, {Map<String, dynamic>? updatedConversation, int? messageId, Object? messageStatus, bool messageChanged = false}) {
    if (!_disposed && !_events.isClosed) {
      _events.add(InboxRealtimeEvent(id, state: _state,
        updatedConversation: updatedConversation, messageId: messageId, messageStatus: messageStatus, messageChanged: messageChanged));
    }
  }

  void _scheduleRetry() {
    if (_disposed || !_foreground || _retry != null) return;
    final delay = Duration(
        seconds: [1, 2, 5, 10, 30][(_retryCount < 4 ? _retryCount : 4)]);
    if (_retryCount < 4) _retryCount++;
    _retry = Timer(delay + Duration(milliseconds: _random.nextInt(400)), () {
      _retry = null;
      unawaited(start());
    });
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _fallback?.cancel();
    _dedupe.clear();
    _typingConversation = null;
    final connection = _connection;
    if (connection != null) unawaited(connection.stop());
    unawaited(_events.close());
  }
}
