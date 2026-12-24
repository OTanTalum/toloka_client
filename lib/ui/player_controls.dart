import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';

/// Готові елементи керування media_kit із жестами: подвійний дотик і
/// горизонтальний рух перемотують, вертикальний змінює яскравість (ліворуч)
/// та гучність (праворуч), довге натискання вмикає швидкість 2×.
class PlayerControls extends StatefulWidget {
  const PlayerControls({super.key, required this.video, required this.title});

  final VideoController video;
  final String title;

  @override
  State<PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends State<PlayerControls> {
  static const _step = Duration(seconds: 10);

  double? _volume;
  double? _brightness;
  bool _ready = false;

  Player get _player => widget.video.player;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    ScreenBrightness.instance.resetApplicationScreenBrightness();
    super.dispose();
  }

  /// Плеєр запам'ятовує налаштування під час появи, тому рівні пристрою й
  /// тривалість фільму мають бути відомі заздалегідь.
  Future<void> _prepare() async {
    if (_player.state.duration == Duration.zero) {
      await _player.stream.duration.firstWhere(
        (d) => d > Duration.zero,
        orElse: () => Duration.zero,
      );
    }
    try {
      VolumeController.instance.showSystemUI = false;
      _volume = await VolumeController.instance.getVolume();
      _brightness = await ScreenBrightness.instance.application;
    } on PlatformException catch (e) {
      debugPrint('Player levels: $e');
    }
    if (mounted) setState(() => _ready = true);
  }

  void _seekBy(Duration offset) {
    final target = _player.state.position + offset;
    final end = _player.state.duration;
    _player.seek(
      target < Duration.zero ? Duration.zero : (target > end ? end : target),
    );
  }

  MaterialVideoControlsThemeData _theme({required bool fullscreen}) =>
      MaterialVideoControlsThemeData(
        seekOnDoubleTap: true,
        seekGesture: true,
        // Пів секунди на піксель незалежно від тривалості фільму.
        horizontalGestureSensitivity: max(
          1,
          _player.state.duration.inSeconds * 2,
        ),
        speedUpOnLongPress: true,
        verticalGestureSensitivity: 250,
        volumeGesture: _volume != null,
        brightnessGesture: _brightness != null,
        initialVolume: _volume,
        initialBrightness: _brightness,
        onVolumeChanged: (value) {
          _volume = value;
          VolumeController.instance.setVolume(value);
        },
        onBrightnessChanged: (value) {
          _brightness = value;
          ScreenBrightness.instance.setApplicationScreenBrightness(value);
        },
        seekBarMargin: fullscreen
            ? const EdgeInsets.fromLTRB(16, 0, 16, 56)
            : EdgeInsets.zero,
        bottomButtonBarMargin: fullscreen
            ? const EdgeInsets.fromLTRB(16, 0, 8, 8)
            : const EdgeInsets.only(left: 16, right: 8),
        topButtonBar: [
          if (fullscreen)
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 16),
              ),
            )
          else
            const Spacer(),
          SpeedMenu(player: _player),
          TracksMenu(player: _player),
        ],
        primaryButtonBar: [
          const Spacer(flex: 2),
          MaterialCustomButton(
            onPressed: () => _seekBy(-_step),
            icon: const Icon(Icons.replay_10),
            iconSize: 36,
          ),
          const Spacer(),
          const MaterialPlayOrPauseButton(iconSize: 48),
          const Spacer(),
          MaterialCustomButton(
            onPressed: () => _seekBy(_step),
            icon: const Icon(Icons.forward_10),
            iconSize: 36,
          ),
          const Spacer(flex: 2),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return MaterialVideoControlsTheme(
      normal: _theme(fullscreen: false),
      fullscreen: _theme(fullscreen: true),
      child: Video(controller: widget.video, controls: MaterialVideoControls),
    );
  }
}

class SpeedMenu extends StatelessWidget {
  const SpeedMenu({super.key, required this.player});

  final Player player;

  @override
  Widget build(BuildContext context) => PopupMenuButton<double>(
    tooltip: 'Швидкість',
    icon: const Icon(Icons.speed, color: Colors.white),
    onSelected: player.setRate,
    itemBuilder: (_) => [
      for (final rate in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
        CheckedPopupMenuItem(
          value: rate,
          checked: player.state.rate == rate,
          child: Text('$rate×'.replaceFirst('.0', '').replaceFirst('.', ',')),
        ),
    ],
  );
}

class TracksMenu extends StatelessWidget {
  const TracksMenu({super.key, required this.player});

  final Player player;

  @override
  Widget build(BuildContext context) => StreamBuilder<Tracks>(
    stream: player.stream.tracks,
    initialData: player.state.tracks,
    builder: (context, snapshot) {
      final tracks = snapshot.data!;
      return PopupMenuButton<VoidCallback>(
        tooltip: 'Звук і субтитри',
        icon: const Icon(Icons.subtitles_outlined, color: Colors.white),
        onSelected: (select) => select(),
        itemBuilder: (_) => [
          const PopupMenuItem(enabled: false, child: Text('Звук')),
          for (final t in tracks.audio.where((t) => int.tryParse(t.id) != null))
            CheckedPopupMenuItem(
              value: () => player.setAudioTrack(t),
              checked: player.state.track.audio.id == t.id,
              child: Text(_trackName(t.id, t.title, t.language)),
            ),
          const PopupMenuItem(enabled: false, child: Text('Субтитри')),
          PopupMenuItem(
            value: () => player.setSubtitleTrack(SubtitleTrack.no()),
            child: const Text('Вимкнути'),
          ),
          for (final t in tracks.subtitle.where(
            (t) => int.tryParse(t.id) != null,
          ))
            CheckedPopupMenuItem(
              value: () => player.setSubtitleTrack(t),
              checked: player.state.track.subtitle.id == t.id,
              child: Text(_trackName(t.id, t.title, t.language)),
            ),
        ],
      );
    },
  );

  String _trackName(String id, String? title, String? language) {
    final name = [?language, ?title].join(' · ');
    return name.isEmpty ? 'Доріжка $id' : name;
  }
}
