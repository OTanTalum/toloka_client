import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../torrent/subtitle_tracks.dart';
import 'formatting.dart';
import 'next_episode.dart';
import 'player_controls.dart';
import 'subtitle_overlay.dart';
import 'theme.dart';

/// Керування пультом: OK — пауза, ліворуч і праворуч — перемотування,
/// вгору або вниз — звук, субтитри та швидкість, «Назад» ховає панель або
/// відмовляється від наступної серії.
class TvPlayerControls extends StatefulWidget {
  const TvPlayerControls({
    super.key,
    required this.video,
    required this.subtitles,
    required this.next,
    required this.title,
  });

  final VideoController video;
  final PlayerSubtitles subtitles;
  final NextEpisode next;
  final String title;

  @override
  State<TvPlayerControls> createState() => _TvPlayerControlsState();
}

class _TvPlayerControlsState extends State<TvPlayerControls> {
  static const _step = Duration(seconds: 10);
  static const _controlsHeight = 120.0;
  static const _hideAfter = Duration(seconds: 5);

  final _videoFocus = FocusNode(debugLabel: 'video');
  final _menuFocus = FocusScopeNode(debugLabel: 'menu');
  final _nextFocus = FocusScopeNode(debugLabel: 'next');
  final _playNextFocus = FocusNode(debugLabel: 'play next');
  NextEpisodeStatus _nextStatus = NextEpisodeStatus.hidden;
  Timer? _hideTimer;
  bool _visible = true;

  Player get _player => widget.video.player;

  @override
  void initState() {
    super.initState();
    widget.next.addListener(_onNext);
    _show();
  }

  @override
  void dispose() {
    widget.next.removeListener(_onNext);
    _hideTimer?.cancel();
    _videoFocus.dispose();
    _menuFocus.dispose();
    _playNextFocus.dispose();
    _nextFocus.dispose();
    super.dispose();
  }

  void _show() {
    if (!_visible) setState(() => _visible = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideAfter, () {
      if (!mounted) return;
      // На паузі або в меню панель лишається. Відкрите меню — окремий
      // маршрут: приховування забрало б у нього фокус.
      final menuOpen = !(ModalRoute.isCurrentOf(context) ?? true);
      if (_player.state.playing && !_menuFocus.hasFocus && !menuOpen) _hide();
    });
  }

  /// Картка забирає фокус у відео, але не у відкритого меню.
  void _onNext() {
    final status = widget.next.status;
    if (status == _nextStatus) return;
    final focused = _videoFocus.hasPrimaryFocus || _nextFocus.hasFocus;
    setState(() => _nextStatus = status);
    if (focused) _focusVideo();
  }

  void _focusVideo() {
    if (!widget.next.offered) return _videoFocus.requestFocus();
    // Кнопки з'являться лише в наступному кадрі.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.next.offered) _playNextFocus.requestFocus();
    });
  }

  void _hide() {
    _focusVideo();
    if (mounted) setState(() => _visible = false);
  }

  void _seekBy(Duration offset) {
    final end = _player.state.duration;
    final target = _player.state.position + offset;
    _player.seek(
      target < Duration.zero ? Duration.zero : (target > end ? end : target),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // Поки вмикається наступна серія, працює лише «Назад».
    if (widget.next.loading) return KeyEventResult.ignored;
    final repeat = event is KeyRepeatEvent;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.mediaRewind:
        _seekBy(-_step);
      case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.mediaFastForward:
        _seekBy(_step);
      case LogicalKeyboardKey.select ||
          LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.space ||
          LogicalKeyboardKey.mediaPlayPause:
        if (!repeat) _player.playOrPause();
      case LogicalKeyboardKey.mediaPlay:
        _player.play();
      case LogicalKeyboardKey.mediaPause || LogicalKeyboardKey.mediaStop:
        _player.pause();
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        _show();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _menuFocus.nextFocus();
        });
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
    _show();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop:
        _nextStatus == NextEpisodeStatus.loading ||
        (!_visible && _nextStatus == NextEpisodeStatus.hidden),
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) return;
      if (widget.next.offered) return widget.next.decline();
      _hide();
    },
    child: Focus(
      focusNode: _videoFocus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Video(
            controller: widget.video,
            controls: NoVideoControls,
            subtitleViewConfiguration: hiddenSubtitleView,
          ),
          SubtitleOverlay(
            player: _player,
            subtitles: widget.subtitles,
            lift: _visible ? _controlsHeight : 0,
          ),
          if (_visible) _overlay(context),
          Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) => _onButtonsKey(
              _nextFocus,
              event,
              leave: _videoFocus.requestFocus,
            ),
            child: FocusScope(
              node: _nextFocus,
              child: NextEpisodeOverlay(
                next: widget.next,
                playFocus: _playNextFocus,
                margin: const EdgeInsets.fromLTRB(48, 24, 48, 136),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _overlay(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xAA000000), Color(0x00000000), Color(0xDD000000)],
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Spacer(),
          StreamBuilder<Duration>(
            stream: _player.stream.position,
            initialData: _player.state.position,
            builder: (context, snapshot) {
              final position = snapshot.data!;
              final duration = _player.state.duration;
              return Row(
                spacing: 16,
                children: [
                  Icon(_player.state.playing ? Icons.play_arrow : Icons.pause),
                  Text(formatPosition(position)),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: duration == Duration.zero
                          ? 0
                          : (position.inMilliseconds / duration.inMilliseconds)
                                .clamp(0, 1),
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                      backgroundColor: const Color(0x55FFFFFF),
                    ),
                  ),
                  Text(formatPosition(duration)),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) =>
                _onButtonsKey(_menuFocus, event, leave: _focusVideo),
            child: FocusScope(
              node: _menuFocus,
              child: Theme(
                data: Theme.of(
                  context,
                ).copyWith(focusColor: AppColors.accent.withValues(alpha: 0.5)),
                child: Row(
                  children: [
                    AudioMenu(player: _player),
                    SubtitlesButton(subtitles: widget.subtitles),
                    SpeedMenu(player: _player),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// Серед кнопок стрілки ходять між ними, а не перемотують.
  /// Вгору або вниз — [leave].
  KeyEventResult _onButtonsKey(
    FocusScopeNode buttons,
    KeyEvent event, {
    required VoidCallback leave,
  }) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        leave();
        _show();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        buttons.previousFocus();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        buttons.nextFocus();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.select || LogicalKeyboardKey.enter:
        // Натискає кнопку сама: далі подія дійшла б до паузи, а зупинена
        // не дійшла б до стандартної дії кнопки.
        final button = FocusManager.instance.primaryFocus?.context;
        if (event is KeyDownEvent && button != null) {
          Actions.maybeInvoke(button, const ActivateIntent());
        }
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }
}
