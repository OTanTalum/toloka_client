import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../torrent/subtitle_tracks.dart';
import 'formatting.dart';
import 'player_controls.dart';
import 'subtitle_overlay.dart';
import 'theme.dart';

/// Керування пультом: OK — пауза, ліворуч і праворуч — перемотування,
/// вгору або вниз — звук, субтитри та швидкість, «Назад» ховає панель.
class TvPlayerControls extends StatefulWidget {
  const TvPlayerControls({
    super.key,
    required this.video,
    required this.subtitles,
    required this.title,
  });

  final VideoController video;
  final PlayerSubtitles subtitles;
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
  Timer? _hideTimer;
  bool _visible = true;

  Player get _player => widget.video.player;

  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _videoFocus.dispose();
    _menuFocus.dispose();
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

  void _hide() {
    _videoFocus.requestFocus();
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
    canPop: !_visible,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _hide();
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
            onKeyEvent: _onMenuKey,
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

  /// У меню стрілки ходять між кнопками, а не перемотують.
  KeyEventResult _onMenuKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        _videoFocus.requestFocus();
        _show();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        _menuFocus.previousFocus();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        _menuFocus.nextFocus();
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
