import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:volume_controller/volume_controller.dart';

import '../../log.dart';
import '../../storage/subtitle_settings.dart';
import '../../torrent/subtitle_tracks.dart';
import '../common/theme.dart';
import '../together/player_room.dart';
import '../together/room_overlay.dart';
import '../together/room_panel.dart';
import 'next_episode.dart';
import 'subtitle_overlay.dart';
import 'subtitle_panel.dart';

/// Готові елементи керування media_kit із жестами: подвійний дотик і
/// горизонтальний рух перемотують, вертикальний змінює яскравість (ліворуч)
/// та гучність (праворуч), довге натискання вмикає швидкість 2×.
class PlayerControls extends StatefulWidget {
  const PlayerControls({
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
  State<PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends State<PlayerControls> {
  static const _step = Duration(seconds: 10);

  double? _volume;
  double? _brightness;
  bool _ready = false;

  /// Скільки панелей керування видно: під час переходу на весь екран — дві.
  /// Без dispose: панель повідомляє про зникнення вже після цього віджета.
  final _controlsShown = ValueNotifier(0);

  /// Чи триває спільний перегляд. Решта змін кімнати панелі не стосується.
  late final _together = ValueNotifier(widget.room.active);

  Player get _player => widget.video.player;

  @override
  void initState() {
    super.initState();
    widget.room.addListener(_onRoom);
    _prepare();
  }

  void _onRoom() => _together.value = widget.room.active;

  @override
  void dispose() {
    widget.room.removeListener(_onRoom);
    _together.dispose();
    ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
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
      _brightness = await ScreenBrightnessPlatform.instance.application;
    } on PlatformException catch (e) {
      appLog.add('Гучність і яскравість', e);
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

  MaterialVideoControlsThemeData _theme({
    required bool fullscreen,
    required bool compact,
  }) => MaterialVideoControlsThemeData(
    seekOnDoubleTap: true,
    seekGesture: true,
    // Пів секунди на піксель незалежно від тривалості фільму.
    horizontalGestureSensitivity: max(1, _player.state.duration.inSeconds * 2),
    // Під час спільного перегляду швидкість одна на всіх.
    speedUpOnLongPress: !widget.room.active,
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
      ScreenBrightnessPlatform.instance.setApplicationScreenBrightness(value);
    },
    seekBarPositionColor: AppColors.accent,
    seekBarThumbColor: AppColors.accent,
    // Повзунок біля самого краю екрана заважав би системним жестам.
    seekBarMargin: fullscreen || compact
        ? const EdgeInsets.fromLTRB(16, 0, 16, 56)
        : EdgeInsets.zero,
    bottomButtonBarMargin: fullscreen || compact
        ? const EdgeInsets.fromLTRB(16, 0, 8, 8)
        : const EdgeInsets.only(left: 16, right: 8),
    topButtonBar: [
      ControlsShown(_controlsShown),
      if (compact) const BackButton(color: Colors.white),
      if (fullscreen || compact)
        Expanded(
          child: PlayerHeading(title: widget.title, status: widget.status),
        )
      else
        const Spacer(),
      RoomButton(room: widget.room, onStart: widget.onStartRoom),
      SpeedMenu(player: _player),
      AudioMenu(player: _player),
      SubtitlesButton(subtitles: widget.subtitles),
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
    final compact = PlayerFrame.isCompact(context);
    return ListenableBuilder(
      listenable: _together,
      builder: (context, _) => _video(compact: compact),
    );
  }

  Widget _video({required bool compact}) => MaterialVideoControlsTheme(
    normal: _theme(fullscreen: false, compact: compact),
    fullscreen: _theme(fullscreen: true, compact: false),
    child: Video(
      controller: widget.video,
      subtitleViewConfiguration: hiddenSubtitleView,
      controls: (state) {
        // Кнопки під повзунком стоять лише там, де відео до самого низу.
        final bottom = state.isFullscreen() || compact ? 104.0 : 64.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            ValueListenableBuilder(
              valueListenable: _controlsShown,
              builder: (_, shown, _) => SubtitleOverlay(
                player: _player,
                subtitles: widget.subtitles,
                lift: shown > 0 ? bottom : 0,
              ),
            ),
            // Після повороту керування саме не помітило б нового вигляду.
            KeyedSubtree(
              key: ValueKey(compact),
              child: MaterialVideoControls(state),
            ),
            RoomOverlay(room: widget.room),
            NextEpisodeOverlay(
              next: widget.next,
              margin: EdgeInsets.fromLTRB(16, 16, 16, bottom),
            ),
          ],
        );
      },
    ),
  );
}

/// media_kit не повідомляє, чи видно керування, але прибирає його з дерева.
class ControlsShown extends StatefulWidget {
  const ControlsShown(this.shown, {super.key});

  final ValueNotifier<int> shown;

  @override
  State<ControlsShown> createState() => _ShownState();
}

class _ShownState extends State<ControlsShown> {
  @override
  void initState() {
    super.initState();
    _add(1);
  }

  @override
  void dispose() {
    _add(-1);
    super.dispose();
  }

  void _add(int step) {
    final shown = widget.shown;
    // Під час побудови дерева повідомляти інші віджети не можна.
    WidgetsBinding.instance.addPostFrameCallback((_) => shown.value += step);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Назва й стан завантаження одним блоком над відео.
class PlayerHeading extends StatelessWidget {
  const PlayerHeading({super.key, required this.title, required this.status});

  final String title;
  final ValueListenable<String> status;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // Висота панелі плеєра стала.
    maxScaleFactor: 1.2,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
        ValueListenableBuilder(
          valueListenable: status,
          builder: (_, text, _) => Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Сторінка навколо відео: назва зверху, стан завантаження знизу.
/// На телефоні боком відео займає весь екран, а назва й стан з'являються
/// разом із керуванням.
class PlayerFrame extends StatelessWidget {
  const PlayerFrame({
    super.key,
    required this.title,
    required this.status,
    required this.child,
    this.desktop = false,
  });

  final String title;

  /// На комп'ютері відео займає все вікно.
  final bool desktop;

  /// null — відео ще не видно.
  final ValueListenable<String>? status;
  final Widget child;

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).height < TileMetrics.lowHeight;

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    final compact = status != null && (desktop || isCompact(context));
    return Scaffold(
      backgroundColor: compact ? Colors.black : null,
      appBar: compact
          ? null
          : AppBar(title: Text(title, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: child),
            if (status != null && !compact)
              Padding(
                padding: const EdgeInsets.all(8),
                child: ValueListenableBuilder(
                  valueListenable: status,
                  builder: (_, text, _) =>
                      Text(text, textAlign: TextAlign.center),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// На відміну від PopupMenuButton, вибір діє, навіть якщо керування плеєра
/// тим часом сховалося разом із кнопкою.
class _PlayerMenu<T> extends StatelessWidget {
  const _PlayerMenu({
    required this.tooltip,
    required this.icon,
    required this.items,
    required this.onSelected,
  });

  final String tooltip;
  final IconData icon;
  final List<PopupMenuEntry<T>> Function() items;
  final ValueChanged<T> onSelected;

  Future<void> _open(BuildContext context) async {
    final entries = items();
    if (entries.isEmpty) return;
    final button = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final selected = await showMenu<T>(
      context: context,
      position: RelativeRect.fromRect(
        button.localToGlobal(Offset.zero, ancestor: overlay) & button.size,
        Offset.zero & overlay.size,
      ),
      items: entries,
    );
    if (selected != null) onSelected(selected);
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    color: Colors.white,
    icon: Icon(icon),
    onPressed: () => _open(context),
  );
}

class SpeedMenu extends StatelessWidget {
  const SpeedMenu({super.key, required this.player});

  final Player player;

  @override
  Widget build(BuildContext context) => _PlayerMenu<double>(
    tooltip: 'Швидкість',
    icon: Icons.speed,
    onSelected: player.setRate,
    items: () => [
      for (final rate in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
        CheckedPopupMenuItem(
          value: rate,
          checked: player.state.rate == rate,
          child: Text('$rate×'.replaceFirst('.0', '').replaceFirst('.', ',')),
        ),
    ],
  );
}

class AudioMenu extends StatelessWidget {
  const AudioMenu({super.key, required this.player});

  final Player player;

  @override
  Widget build(BuildContext context) => StreamBuilder<Tracks>(
    stream: player.stream.tracks,
    initialData: player.state.tracks,
    builder: (context, snapshot) => _PlayerMenu<AudioTrack>(
      tooltip: 'Звук',
      icon: Icons.audiotrack_outlined,
      onSelected: player.setAudioTrack,
      items: () => [
        for (final t in snapshot.data!.audio.where(
          (t) => int.tryParse(t.id) != null,
        ))
          CheckedPopupMenuItem(
            value: t,
            checked: player.state.track.audio.id == t.id,
            child: Text(_trackName(t)),
          ),
      ],
    ),
  );

  String _trackName(AudioTrack track) {
    final name = [?languageName(track.language), ?track.title].join(' · ');
    return name.isEmpty ? 'Доріжка ${track.id}' : name;
  }
}

class SubtitlesButton extends StatelessWidget {
  const SubtitlesButton({super.key, required this.subtitles});

  final PlayerSubtitles subtitles;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Субтитри',
    color: Colors.white,
    icon: const Icon(Icons.subtitles_outlined),
    onPressed: () => showSubtitlePanel(context, subtitles: subtitles),
  );
}
