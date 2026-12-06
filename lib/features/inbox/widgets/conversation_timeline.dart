import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../inbox_models.dart';
import 'inbox_message_bubble.dart';
import 'inbox_skeleton.dart';

/// The API supplies a count, not an exact last-read message ID. Only use
/// identifiable inbound messages; do not guess when older history is missing.
int? initialUnreadBoundary(List<InboxMessage> messages, int unreadCount) {
  if (unreadCount <= 0) return null;
  final inbound = messages.where((m) =>
      const ['1', 'inbound'].contains(m.direction.toString().toLowerCase()))
      .toList()..sort((a,b) => a.id.compareTo(b.id));
  return inbound.length < unreadCount ? null : inbound[inbound.length - unreadCount].id;
}

bool sameMessageDay(DateTime? first, DateTime? second) {
  if (first == null || second == null) return false;
  final a = first.toLocal(), b = second.toLocal();
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

String messageDayLabel(DateTime date, {DateTime? now}) {
  final local = date.toLocal(), today = (now ?? DateTime.now()).toLocal();
  final difference = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(local.year, local.month, local.day)).inDays;
  if (difference == 0) return 'Today';
  if (difference == 1) return 'Yesterday';
  return DateFormat('d MMM yyyy').format(local);
}

class ConversationTimeline extends StatefulWidget {
  const ConversationTimeline({super.key, required this.messages, this.currentAgentName,
    required this.hasMore, required this.loadingOlder, this.historyError,
    required this.searching, this.unreadBoundaryId,
    required this.unreadBoundaryIncomplete, required this.jumpRequest,
    required this.hasFreshHistory, required this.historyGap,
    required this.onLoadOlder, required this.onLatestVisible});

  final List<InboxMessage> messages;
  final String? currentAgentName;
  final bool hasMore, loadingOlder, searching, unreadBoundaryIncomplete,
      hasFreshHistory, historyGap;
  final String? historyError;
  final int? unreadBoundaryId;
  final int jumpRequest;
  final Future<void> Function() onLoadOlder;
  final VoidCallback onLatestVisible;

  @override
  State<ConversationTimeline> createState() => _ConversationTimelineState();
}

class _ConversationTimelineState extends State<ConversationTimeline> {
  final _scroll = ScrollController();
  final _viewport = GlobalKey();
  final _rowKeys = <int, GlobalKey>{};
  List<InboxMessage> _rows = const [];
  Map<int, int> _indexes = const {};
  bool _pruneQueued = false;

  void _updateRows() {
    _rows = widget.messages.reversed.toList(growable: false);
    _indexes = {for (var i = 0; i < _rows.length; i++) _rows[i].id: i};
  }
  void _pruneDetachedKeys() {
    if (_pruneQueued) return;
    _pruneQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pruneQueued = false;
      if (mounted) _rowKeys.removeWhere((_, key) => key.currentContext == null);
    });
  }
  bool _away = false;
  bool _requestingOlder = false;
  bool _adjusting = false;
  bool _latestCallbackQueued = false;
  bool _userScrolled = false;
  int _newCount = 0;
  int _frameGeneration = 0;

  bool get _nearLatest => !_scroll.hasClients || _scroll.offset <= 80;
  bool get _nearOldest => _scroll.hasClients &&
      _scroll.position.maxScrollExtent - _scroll.offset < 220;

  @override
  void initState() {
    super.initState();
    _updateRows();
    _scroll.addListener(_onScroll);
    _afterLayout();
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  ({int id, double top})? _anchor() {
    final viewport = _viewport.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return null;
    final top = viewport.localToGlobal(Offset.zero).dy;
    final bottom = top + viewport.size.height;
    ({int id, double top})? anchor;
    for (final entry in _rowKeys.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero).dy;
      if (y >= top && y < bottom && (anchor == null || y < anchor.top)) {
        anchor = (id: entry.key, top: y);
      }
    }
    return anchor;
  }

  @override
  void didUpdateWidget(covariant ConversationTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedScope = oldWidget.searching != widget.searching;
    final rowsChanged = !identical(oldWidget.messages, widget.messages);
    if (rowsChanged) _updateRows();
    final jump = oldWidget.jumpRequest != widget.jumpRequest || changedScope;
    final latest = oldWidget.messages.isEmpty ? null : oldWidget.messages.last.id;
    final added = !rowsChanged || latest == null || widget.searching || changedScope ? 0 :
        widget.messages.where((m) => m.id > latest).length;
    final near = _nearLatest;
    final anchor = !jump && !near && !widget.searching && added > 0 ? _anchor() : null;
    if (jump || near) {
      _newCount = 0;
    } else {
      _newCount += added;
    }
    if (changedScope) _userScrolled = false;
    if (rowsChanged) _rowKeys.removeWhere((id, key) => !_indexes.containsKey(id) && key.currentContext == null);
    _afterLayout(jump: jump || (near && added > 0), anchor: anchor);
  }

  void _afterLayout({bool jump = false, ({int id, double top})? anchor}) {
    final generation = ++_frameGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _frameGeneration || !_scroll.hasClients) return;
      _adjusting = true;
      if (jump) {
        _scroll.jumpTo(0);
      } else if (anchor != null) {
        final box = _rowKeys[anchor.id]?.currentContext?.findRenderObject();
        if (box is RenderBox && box.attached && box.hasSize) {
          final delta = anchor.top - box.localToGlobal(Offset.zero).dy;
          // Reverse viewport: increasing offset moves the row downward.
          final corrected = (_scroll.offset + delta).clamp(0.0,
              _scroll.position.maxScrollExtent).toDouble();
          if (delta.abs() > 1) _scroll.jumpTo(corrected);
        }
      }
      _adjusting = false;
      _onScroll();
    });
  }

  void _onScroll() {
    if (!mounted || _adjusting || !_scroll.hasClients) return;
    _pruneDetachedKeys();
    final away = !_nearLatest;
    if (_away != away || (!away && _newCount > 0)) {
      setState(() {
        _away = away;
        if (!away) _newCount = 0;
      });
    }
    if (!away && widget.hasFreshHistory && !widget.searching && !_latestCallbackQueued) {
      _latestCallbackQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _latestCallbackQueued = false;
        if (mounted && _nearLatest && widget.hasFreshHistory && !widget.searching) widget.onLatestVisible();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    if (_userScrolled && _nearOldest && !widget.searching &&
        widget.hasMore && !widget.loadingOlder && widget.historyError == null) {
      _loadOlder();
    }
  }

  void _loadOlder() {
    if (_requestingOlder || widget.loadingOlder || !widget.hasMore) return;
    _requestingOlder = true;
    // Avoid mutating the parent while a scroll/layout notification is running.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await widget.onLoadOlder();
      } finally {
        _requestingOlder = false;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _goLatest() {
    if (!_scroll.hasClients) return;
    unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rows = _rows;
    final indexes = _indexes;
    _pruneDetachedKeys();
    return ColoredBox(
      key: _viewport,
      color: colors.surfaceContainerLow,
      child: Stack(children: [
        NotificationListener<ScrollUpdateNotification>(
          onNotification: (notice) {
            if (notice.dragDetails != null) {
              _userScrolled = true;
              if (_nearOldest && !widget.searching && widget.historyError == null) _loadOlder();
            }
            return false;
          },
          child: ListView.builder(
            controller: _scroll,
            addAutomaticKeepAlives: false,
            reverse: true,
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
            itemCount: rows.length + (widget.hasMore ? 1 : 0),
            findChildIndexCallback: (key) => key is ValueKey<int> ? indexes[key.value] : null,
            itemBuilder: (context, index) {
              if (index == rows.length) {
                return Column(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.unreadBoundaryIncomplete && !widget.searching)
                    const _TimelineLabel('Unread boundary not available in loaded history'),
                  if (widget.loadingOlder)
                    Semantics(label: 'Loading older messages', child: const MessageBubbleSkeleton(long: true))
                  else TextButton(
                    onPressed: _loadOlder,
                    child: Text(widget.historyError ?? (widget.historyGap ? 'Load missing history' : 'Load older messages')),
                  ),
                ]);
              }
              final message = rows[index];
              final preceding = index + 1 < rows.length ? rows[index + 1] : null;
              final date = message.createdAt;
              return KeyedSubtree(
                key: ValueKey<int>(message.id),
                child: Column(
                  key: _rowKeys.putIfAbsent(message.id, GlobalKey.new),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (date != null && !sameMessageDay(date, preceding?.createdAt))
                      _TimelineLabel(messageDayLabel(date)),
                    if (!widget.searching && message.id == widget.unreadBoundaryId)
                      const _TimelineLabel('Unread messages', emphasis: true),
                    InboxMessageBubble(message: message, currentAgentName: widget.currentAgentName),
                  ],
                ),
              );
            },
          ),
        ),
        if (_away && !widget.searching)
          Positioned(right: 12, bottom: 8, child: IconButton.filledTonal(
            onPressed: _goLatest,
            tooltip: switch (_newCount) {
              0 => 'Jump to latest message',
              1 => 'Jump to latest message, 1 new message',
              _ => 'Jump to latest message, $_newCount new messages',
            },
            icon: const Icon(Icons.keyboard_arrow_down),
          )),
      ]),
    );
  }
}

class _TimelineLabel extends StatelessWidget {
  const _TimelineLabel(this.label, {this.emphasis = false});
  final String label;
  final bool emphasis;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(label, textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: emphasis ? colors.primary : colors.onSurfaceVariant,
          fontWeight: emphasis ? FontWeight.w700 : FontWeight.w500)),
    );
  }
}
