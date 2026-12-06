import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:signalr_netcore/signalr_client.dart';

import '../api/api_config.dart';
import '../auth/auth_controller.dart';
import '../auth/secure_session_store.dart';

enum InboxConnectionState { connecting, connected, reconnecting, disconnected }

/// Tenant-scoped notifications; content is never logged.
class InboxRealtimeEvent {
  const InboxRealtimeEvent(this.conversationId, {
    InboxConnectionState? state = InboxConnectionState.connected,
    bool? requiresSync = true,
    this.updatedConversation,
    this.messageId,
    this.messageStatus,
  }) : _eventState = state, _requiresSync = requiresSync;

  /// Null means the connection was restored and all visible data must be synced.
  final int? conversationId;
  // Existing event instances may survive a Flutter hot reload. Newly added
  // fields can be null until the next hub event or a full restart.
  final InboxConnectionState? _eventState;
  final bool? _requiresSync;
  InboxConnectionState get state => _eventState ?? InboxConnectionState.connecting;
  bool get requiresSync => _requiresSync ?? true;
  final Map<String, dynamic>? updatedConversation;
  final int? messageId;
  final Object? messageStatus;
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
  bool _disposed = false;
  bool _starting = false;
  int _retryCount = 0;
  InboxConnectionState? _state = InboxConnectionState.connecting;

  void resume() {
    if (_disposed) return;
    _emit(null); // Refresh REST data even if the hub is still reconnecting.
    if (_connection == null || _connection!.state == HubConnectionState.Disconnected) {
      _retry?.cancel();
      _retry = null;
      unawaited(start());
    }
  }

  Stream<InboxRealtimeEvent> get events => _events.stream;

  Future<void> start() async {
    if (_disposed || _starting) return;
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
    ]) {
      connection.on(name, (arguments) {
        if (_disposed || arguments == null || arguments.isEmpty) return;
        final payload = arguments.first;
        if (payload is! Map) return;
        final idValue = payload['conversationId'] ?? payload['ConversationId'];
        final id = idValue is num ? idValue.toInt() : int.tryParse('$idValue');
        if (id == null || id <= 0) return;
        final messageIdValue = payload['messageId'] ?? payload['MessageId'];
        final messageId = int.tryParse('$messageIdValue');
        _emit(id,
          updatedConversation: name == 'conversation.updated' ? Map<String, dynamic>.from(payload) : null,
          messageId: name == 'conversation.message.status.changed' ? messageId : null,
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
      _emit(null);
    });
    connection.onclose(({error}) {
      if (!_disposed) { _setState(InboxConnectionState.disconnected); _scheduleRetry(); }
    });
    return connection;
  }

  void _setState(InboxConnectionState state) {
    _state = state;
    if (!_disposed && !_events.isClosed) {
      _events.add(InboxRealtimeEvent(null, state: state, requiresSync: false));
    }
  }

  void _emit(int? id, {Map<String, dynamic>? updatedConversation, int? messageId, Object? messageStatus}) {
    if (!_disposed && !_events.isClosed) {
      _events.add(InboxRealtimeEvent(id, state: _state ?? InboxConnectionState.connecting,
        updatedConversation: updatedConversation, messageId: messageId, messageStatus: messageStatus));
    }
  }

  void _scheduleRetry() {
    if (_disposed || _retry != null) return;
    final delay = Duration(
        seconds: [1, 2, 5, 10, 30][(_retryCount < 4 ? _retryCount : 4)]);
    if (_retryCount < 4) _retryCount++;
    _retry = Timer(delay, () {
      _retry = null;
      unawaited(start());
    });
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    final connection = _connection;
    if (connection != null) unawaited(connection.stop());
    unawaited(_events.close());
  }
}
