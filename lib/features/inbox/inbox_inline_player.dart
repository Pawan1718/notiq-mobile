import 'dart:async';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';

/// Same inline playback as Notiq Web; only load on explicit play.
class InboxInlinePlayer extends StatefulWidget {
  const InboxInlinePlayer({super.key, required this.uri, required this.isVideo,
    required this.foreground});
  final Uri uri;
  final bool isVideo;
  final Color foreground;
  @override
  State<InboxInlinePlayer> createState() => _InboxInlinePlayerState();
}

class _InboxInlinePlayerState extends State<InboxInlinePlayer> with WidgetsBindingObserver {
  AudioPlayer? audio;
  VideoPlayerController? video;
  StreamSubscription<PlayerState>? audioEvents;
  StreamSubscription<Duration>? positionEvents;
  bool loading = false;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if (audio != null) unawaited(audio!.pause());
      if (video != null) unawaited(video!.pause());
    }
  }

  Future<void> toggle() async {
    if (loading) return;
    if (audio != null || video != null) {
      try {
        if (video != null) {
          final v = video!;
          if (v.value.isPlaying) { await v.pause(); }
          else {
            if (v.value.position >= v.value.duration) await v.seekTo(Duration.zero);
            await v.play();
          }
        } else {
          final a = audio!;
          if (a.playing && a.processingState != ProcessingState.completed) {
            await a.pause();
          } else {
            if (a.processingState == ProcessingState.completed) await a.seek(Duration.zero);
            unawaited(a.play().catchError((Object e) {
              if (mounted) setState(() => failed = true);
            }));
          }
        }
      } catch (_) { if (mounted) setState(() => failed = true); }
      return;
    }
    setState(() { loading = true; failed = false; });
    try {
      if (widget.isVideo) {
        final v = VideoPlayerController.networkUrl(widget.uri);
        video = v;
        await v.initialize();
        if (!mounted) return;
        v.addListener(refresh);
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) await v.play();
      } else {
        final a = AudioPlayer();
        audio = a;
        audioEvents = a.playerStateStream.listen((_) => refresh(), onError: (Object e) {
          if (mounted) setState(() => failed = true);
        });
        positionEvents = a.positionStream.listen((_) => refresh());
        await a.setUrl(widget.uri.toString());
        if (!mounted) return;
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          unawaited(a.play().catchError((Object e) {
            if (mounted) setState(() => failed = true);
          }));
        }
      }
    } catch (_) {
      if (!mounted) return;
      release();
      setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void refresh() { if (mounted) setState(() {}); }
  void release() {
    final a = audio; final v = video;
    audio = null; video = null;
    if (audioEvents != null) unawaited(audioEvents!.cancel());
    if (positionEvents != null) unawaited(positionEvents!.cancel());
    audioEvents = null; positionEvents = null;
    if (a != null) unawaited(a.dispose());
    if (v != null) { v.removeListener(refresh); unawaited(v.dispose()); }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    release();
    super.dispose();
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
      if (initialized) AspectRatio(
        aspectRatio: video!.value.aspectRatio > 0 ? video!.value.aspectRatio : 16 / 9,
        child: VideoPlayer(video!)),
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (loading) const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
        else IconButton(
          color: widget.foreground,
          tooltip: playing ? 'Pause' : 'Play',
          onPressed: () {
            if (failed) { release(); setState(() => failed = false); }
            unawaited(toggle());
          },
          icon: Icon(playing ? Icons.pause_circle_outline : Icons.play_circle_outline)),
        Flexible(child: Text(failed ? 'Playback failed · Retry' :
          widget.isVideo ? 'Video' : 'Audio', style: TextStyle(color: widget.foreground))),
      ]),
      if (max > 0) Slider(
        value: position.inMilliseconds.toDouble().clamp(0.0, max).toDouble(),
        max: max,
        onChanged: loading ? null : (value) {
          final target = Duration(milliseconds: value.round());
          if (video != null) unawaited(video!.seekTo(target));
          if (audio != null) unawaited(audio!.seek(target));
        }),
    ]);
  }
}
