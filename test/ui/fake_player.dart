import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Відкрите відео з доріжками, але без libmpv і зображення.
Player fakePlayer({
  Duration position = const Duration(minutes: 41, seconds: 7),
  Duration duration = const Duration(hours: 2, minutes: 46),
  String subtitle = '',
}) => Player(
  platformPlayer: _Platform()
    ..state = PlayerState(
      playing: true,
      position: position,
      duration: duration,
      width: 1920,
      height: 1080,
      subtitle: [subtitle, ''],
      tracks: const Tracks(
        audio: [
          AudioTrack('1', 'Дубляж студії «Постмодерн»', 'ukr'),
          AudioTrack('2', 'Original', 'eng'),
        ],
      ),
    ),
);

/// Плеєр, станом якого керує тест; запам'ятовує, що й звідки відкривали.
class ScriptedPlayer {
  final _platform = _ScriptedPlatform();
  late final player = Player(platformPlayer: _platform);

  List<Media> get opened => _platform.opened;
  List<bool> get played => _platform.played;

  void at(Duration position, {required bool playing}) => _platform.state =
      _platform.state.copyWith(position: position, playing: playing);
}

class _ScriptedPlatform extends _Platform {
  final opened = <Media>[];
  final played = <bool>[];

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final media = playable as Media;
    opened.add(media);
    played.add(play);
    state = state.copyWith(
      position: media.start ?? Duration.zero,
      duration: const Duration(hours: 2),
      playing: play,
    );
  }

  @override
  Future<void> stop() async => state = const PlayerState();

  @override
  Future<void> play() async => state = state.copyWith(playing: true);

  @override
  Future<void> pause() async => state = state.copyWith(playing: false);
}

class _Platform extends PlatformPlayer {
  _Platform() : super(configuration: const PlayerConfiguration());

  @override
  Future<void> playOrPause() async {
    state = state.copyWith(playing: !state.playing);
    playingController.add(state.playing);
  }

  @override
  Future<void> seek(Duration duration) async {
    state = state.copyWith(position: duration);
    positionController.add(duration);
  }

  @override
  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume);
    volumeController.add(volume);
  }

  @override
  Future<void> setRate(double rate) async => state = state.copyWith(rate: rate);
}

class FakeVideo implements VideoController {
  FakeVideo(this.player);

  @override
  final Player player;
  @override
  final platform = Completer<PlatformVideoController>();
  @override
  final notifier = ValueNotifier<PlatformVideoController?>(null);
  @override
  final id = ValueNotifier<int?>(null);
  @override
  final rect = ValueNotifier<Rect?>(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Гучність і яскравість пристрою, без яких керування не з'являється.
void mockDeviceLevels(WidgetTester tester) {
  for (final name in const [
    'com.kurenai7968.volume_controller.method',
    'github.com/aaassseee/screen_brightness',
  ]) {
    final channel = MethodChannel(name);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 0.5);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }
}
