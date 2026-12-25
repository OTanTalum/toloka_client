import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../torrent/subtitle_tracks.dart';
import '../common/motion.dart';
import '../common/theme.dart';
import '../together/player_room.dart';
import '../together/room_overlay.dart';
import '../together/room_panel.dart';
import 'mini_window.dart';
import 'next_episode.dart';
import 'player_controls.dart';
import 'subtitle_overlay.dart';

/// Керування мишею та клавіатурою: клік — пауза, подвійний клік або F — весь
/// екран, пробіл — пауза, ← → — перемотування, ↑ ↓ і коліщатко — гучність,
/// M — без звуку, P — маленьке вікно поверх усіх, Esc — вийти з нього або з
/// повного екрана, а потім із плеєра.
class DesktopPlayerControls extends StatefulWidget {
  const DesktopPlayerControls({
    super.key,
    required this.video,
    required this.subtitles,
    required this.next,
    required this.room,
    required this.onStartRoom,
    required this.title,
    required this.status,
  });

  final VideoController video;
  final PlayerSubtitles subtitles;
  final NextEpisode next;
  final PlayerRoom room;
  final RoomStarter onStartRoom;
  final String title;
  final ValueListenable<String> status;

  @override
  State<DesktopPlayerControls> createState() => _DesktopPlayerControlsState();
}

class _DesktopPlayerControlsState extends State<DesktopPlayerControls> {
  static const _step = Duration(seconds: 10);
  static const _controlsHeight = 104.0;

  /// Гучність для наступного відео, доки застосунок відкрито.
  static double _volume = 100;

  final _videoKey = GlobalKey<VideoState>();

  /// Без dispose: панель повідомляє про зникнення вже після цього віджета.
  final _controlsShown = ValueNotifier(0);
  final _mini = ValueNotifier(false);
  late final StreamSubscription<double> _volumes;
  double _beforeMute = 100;

  Player get _player => widget.video.player;

  @override
  void initState() {
    super.initState();
    _player.setVolume(_volume);
    _volumes = _player.stream.volume.listen((value) => _volume = value);
  }

  @override
  void dispose() {
    _volumes.cancel();
    if (_mini.value) MiniWindow.close();
    super.dispose();
  }

  void _seekBy(Duration offset) {
    final target = _player.state.position + offset;
    final end = _player.state.duration;
    _player.seek(
      target < Duration.zero ? Duration.zero : (target > end ? end : target),
    );
  }

  void _louder(double step) =>
      _player.setVolume((_player.state.volume + step).clamp(0, 100));

  void _mute() {
    final volume = _player.state.volume;
    if (volume > 0) _beforeMute = volume;
    _player.setVolume(volume > 0 ? 0 : _beforeMute);
  }

  Future<void> _openMini() async {
    final video = _videoKey.currentState;
    if (video != null && video.isFullscreen()) await video.exitFullscreen();
    if (!mounted) return;
    _mini.value = true;
    final width = _player.state.width ?? 0;
    final height = _player.state.height ?? 0;
    await MiniWindow.open(width > 0 && height > 0 ? width / height : 16 / 9);
  }

  Future<void> _closeMini() async {
    await MiniWindow.close();
    _mini.value = false;
  }

  Future<void> _toggleFullscreen() async {
    if (_mini.value) {
      await _closeMini();
      // Під повноекранним маршрутом плеєр лишився б із розміром малого вікна.
      await WidgetsBinding.instance.endOfFrame;
    }
    await _videoKey.currentState?.toggleFullscreen();
  }

  void _escape() {
    final video = _videoKey.currentState;
    if (_mini.value) {
      _closeMini();
    } else if (video != null && video.isFullscreen()) {
      video.exitFullscreen();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  late final _shortcuts = <ShortcutActivator, VoidCallback>{
    const SingleActivator(LogicalKeyboardKey.space, includeRepeats: false):
        _player.playOrPause,
    const SingleActivator(
      LogicalKeyboardKey.mediaPlayPause,
      includeRepeats: false,
    ): _player.playOrPause,
    const SingleActivator(LogicalKeyboardKey.mediaPlay): _player.play,
    const SingleActivator(LogicalKeyboardKey.mediaPause): _player.pause,
    const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seekBy(-_step),
    const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seekBy(_step),
    const SingleActivator(LogicalKeyboardKey.arrowUp): () => _louder(5),
    const SingleActivator(LogicalKeyboardKey.arrowDown): () => _louder(-5),
    const SingleActivator(LogicalKeyboardKey.keyM, includeRepeats: false):
        _mute,
    const SingleActivator(LogicalKeyboardKey.keyF, includeRepeats: false):
        _toggleFullscreen,
    const SingleActivator(LogicalKeyboardKey.keyP, includeRepeats: false): () =>
        _mini.value ? _closeMini() : _openMini(),
    const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
        _escape,
  };

  late final _theme = MaterialDesktopVideoControlsThemeData(
    playAndPauseOnTap: true,
    hideMouseOnControlsRemoval: true,
    visibleOnMount: true,
    keyboardShortcuts: _shortcuts,
    // Субтитри малює SubtitleOverlay.
    shiftSubtitlesOnControlsVisibilityChange: false,
    seekBarPositionColor: AppColors.accent,
    seekBarThumbColor: AppColors.accent,
    topButtonBar: [
      ControlsShown(_controlsShown),
      ExcludeFocus(
        child: BackButton(color: Colors.white, onPressed: _escape),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: PlayerHeading(title: widget.title, status: widget.status),
      ),
    ],
    // Кнопки стоять унизу: там клік не ставить відео на паузу.
    // Без фокуса, бо пробіл має ставити паузу, а не натискати їх.
    bottomButtonBar: [
      const MaterialDesktopPlayOrPauseButton(),
      MaterialDesktopCustomButton(
        onPressed: () => _seekBy(-_step),
        icon: const Icon(Icons.replay_10),
      ),
      MaterialDesktopCustomButton(
        onPressed: () => _seekBy(_step),
        icon: const Icon(Icons.forward_10),
      ),
      const MaterialDesktopVolumeButton(),
      const MaterialDesktopPositionIndicator(),
      const Spacer(),
      ExcludeFocus(
        child: RoomButton(room: widget.room, onStart: widget.onStartRoom),
      ),
      ExcludeFocus(child: SpeedMenu(player: _player)),
      ExcludeFocus(child: AudioMenu(player: _player)),
      ExcludeFocus(child: SubtitlesButton(subtitles: widget.subtitles)),
      ExcludeFocus(
        child: IconButton(
          tooltip: 'Поверх усіх вікон',
          color: Colors.white,
          icon: const Icon(Icons.picture_in_picture_alt),
          onPressed: _openMini,
        ),
      ),
      const MaterialDesktopFullscreenButton(),
    ],
  );

  @override
  Widget build(BuildContext context) => MaterialDesktopVideoControlsTheme(
    normal: _theme,
    fullscreen: _theme,
    child: Video(
      key: _videoKey,
      controller: widget.video,
      pauseUponEnteringBackgroundMode: false,
      subtitleViewConfiguration: hiddenSubtitleView,
      controls: (state) => ValueListenableBuilder(
        valueListenable: _mini,
        builder: (_, mini, _) => _controls(state, mini: mini),
      ),
    ),
  );

  Widget _controls(VideoState state, {required bool mini}) => Stack(
    fit: StackFit.expand,
    children: [
      ValueListenableBuilder(
        valueListenable: _controlsShown,
        builder: (_, shown, _) => SubtitleOverlay(
          player: _player,
          subtitles: widget.subtitles,
          lift: shown == 0
              ? 0
              : mini
              ? MiniControls.barHeight
              : _controlsHeight,
        ),
      ),
      // Власне затемнення media_kit заслабке для світлих кадрів.
      IgnorePointer(
        child: ValueListenableBuilder(
          valueListenable: _controlsShown,
          builder: (context, shown, child) => AnimatedOpacity(
            opacity: shown > 0 ? 1 : 0,
            duration: motion(context, 150),
            child: child,
          ),
          child: const _Shade(),
        ),
      ),
      if (mini)
        MiniControls(
          player: _player,
          shortcuts: _shortcuts,
          shown: _controlsShown,
          onSeekBy: _seekBy,
          onMute: _mute,
          onClose: _closeMini,
        )
      else
        MaterialDesktopVideoControls(state),
      RoomOverlay(room: widget.room),
      NextEpisodeOverlay(
        next: widget.next,
        margin: mini
            ? const EdgeInsets.all(12)
            : const EdgeInsets.fromLTRB(16, 16, 16, _controlsHeight),
      ),
    ],
  );
}

class _Shade extends StatelessWidget {
  const _Shade();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0, 0.18, 0.78, 1],
        colors: [
          Color(0xAA000000),
          Color(0x00000000),
          Color(0x00000000),
          Color(0xCC000000),
        ],
      ),
    ),
  );
}
