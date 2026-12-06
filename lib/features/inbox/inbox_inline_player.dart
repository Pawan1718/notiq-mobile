import 'dart:async';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';

/// Only one media player owns playback at a time, including pending loads.
class InboxPlaybackCoordinator {
  static Object? _owner;
  static VoidCallback? _release;
  static void claim(Object owner, VoidCallback release) {
    if (identical(_owner, owner)) return;
    stop();
    _owner = owner;
    _release = release;
  }
  static bool owns(Object owner) => identical(_owner, owner);
  static void relinquish(Object owner) {
    if (owns(owner)) { _owner = null; _release = null; }
  }
  static void stop() {
    final release = _release;
    _owner = null; _release = null;
    release?.call();
  }
}

class InboxInlinePlayer extends StatefulWidget {
  const InboxInlinePlayer({super.key, required this.uri, required this.isVideo,
    required this.foreground, this.maxVideoHeight = 320});
  final Uri uri;
  final bool isVideo;
  final Color foreground;
  final double maxVideoHeight;
  @override
  State<InboxInlinePlayer> createState() => _InboxInlinePlayerState();
}

class _InboxInlinePlayerState extends State<InboxInlinePlayer> with WidgetsBindingObserver {
  AudioPlayer? audio;
  VideoPlayerController? video;
  StreamSubscription<PlayerState>? audioEvents;
  StreamSubscription<Duration>? positionEvents;
  bool loading = false, failed = false, _disposed = false;
  int _generation = 0;
  int _lastPositionSecond = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) release();
  }

  bool _valid(int generation) => mounted && !_disposed &&
      generation == _generation && InboxPlaybackCoordinator.owns(this);

  Future<void> toggle() async {
    if (loading || _disposed) return;
    if (audio == null && video == null) {
      setState(() { loading = true; failed = false; });
      final accepted = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: const Text('Play attachment?'),
        content: Text('Stream media from ${widget.uri.host}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Play')),
        ],
      ));
      if (!mounted || _disposed) return;
      if (accepted != true) { setState(() => loading = false); return; }
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        setState(() => loading = false); return;
      }
      InboxPlaybackCoordinator.claim(this, release);
      final generation = ++_generation;
      try {
        if (widget.isVideo) {
          final v = VideoPlayerController.networkUrl(widget.uri);
          video = v;
          await v.initialize();
          if (!_valid(generation)) return;
          v.addListener(refresh);
          await v.play();
        } else {
          final a = AudioPlayer();
          audio = a;
          audioEvents = a.playerStateStream.listen((_) => refresh(),
            onError: (Object e) => _fail(generation));
          positionEvents = a.positionStream.listen((position) {
            if (position.inSeconds != _lastPositionSecond) {
              _lastPositionSecond = position.inSeconds;
              refresh();
            }
          });
          await a.setUrl(widget.uri.toString());
          if (!_valid(generation)) return;
          unawaited(a.play().catchError((Object e) => _fail(generation)));
        }
      } catch (_) {
        _fail(generation);
      } finally {
        if (_valid(generation)) setState(() => loading = false);
      }
      return;
    }
    final generation = _generation;
    try {
      if (video != null) {
        final v = video!;
        if (v.value.isPlaying) { await v.pause(); }
        else {
          if (v.value.position >= v.value.duration) await v.seekTo(Duration.zero);
          if (_valid(generation)) await v.play();
        }
      } else {
        final a = audio!;
        if (a.playing && a.processingState != ProcessingState.completed) {
          await a.pause();
        } else {
          if (a.processingState == ProcessingState.completed) await a.seek(Duration.zero);
          if (_valid(generation)) unawaited(a.play().catchError((Object e) => _fail(generation)));
        }
      }
    } catch (_) { _fail(generation); }
  }

  void _fail(int generation) {
    if (!_valid(generation)) return;
    release();
    if (mounted && !_disposed) setState(() => failed = true);
  }

  void refresh() {
    if (!mounted || _disposed) return;
    if (video?.value.hasError == true) { _fail(_generation); return; }
    setState(() {});
  }

  void release() {
    _generation++;
    InboxPlaybackCoordinator.relinquish(this);
    final a = audio, v = video;
    audio = null; video = null;
    if (audioEvents != null) unawaited(audioEvents!.cancel());
    if (positionEvents != null) unawaited(positionEvents!.cancel());
    audioEvents = null; positionEvents = null;
    if (a != null) unawaited(a.dispose().catchError((Object _) {}));
    if (v != null) {
      v.removeListener(refresh);
      unawaited(v.dispose().catchError((Object _) {}));
    }
    loading = false;
    if (mounted && !_disposed) setState(() {});
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    release();
    super.dispose();
  }

  Future<void> seek(double value) async {
    final generation = _generation;
    final target = Duration(milliseconds: value.round());
    try {
      if (video != null) await video!.seekTo(target);
      else if (audio != null) await audio!.seek(target);
    } catch (_) { _fail(generation); }
  }

  String durationLabel(Duration value) {
    final seconds = value.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final initialized = video?.value.isInitialized == true;
    final playing = video?.value.isPlaying ?? (audio?.playing == true &&
      audio?.processingState != ProcessingState.completed);
    final duration = video?.value.duration ?? audio?.duration ?? Duration.zero;
    final position = video?.value.position ?? audio?.position ?? Duration.zero;
    final max = duration.inMilliseconds.toDouble();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (initialized) ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.maxVideoHeight),
        child: AspectRatio(aspectRatio: video!.value.aspectRatio > 0 ? video!.value.aspectRatio : 16 / 9,
          child: VideoPlayer(video!)),
      ),
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (loading) const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
        else IconButton(
          color: widget.foreground, tooltip: playing ? 'Pause' : failed ? 'Retry playback' : 'Play',
          onPressed: () => unawaited(toggle()),
          icon: Icon(playing ? Icons.pause_circle_outline : Icons.play_circle_outline)),
        Flexible(child: Text(failed ? 'Playback failed · Retry' :
          widget.isVideo ? 'Video' : 'Audio', style: TextStyle(color: widget.foreground))),
      ]),
      if (max > 0) ...[
        Slider(value: position.inMilliseconds.toDouble().clamp(0.0, max).toDouble(),
          max: max, onChanged: loading ? null : (value) => unawaited(seek(value))),
        Text('${durationLabel(position)} / ${durationLabel(duration)}',
          style: TextStyle(color: widget.foreground, fontSize: 12)),
      ],
    ]);
  }
}
