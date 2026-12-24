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
