import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/ui/player/tv_video.dart';

void main() {
  const channel = MethodChannel('toloka_client/video');
  late _Engine engine;
  late TvVideo video;
  late List<MethodCall> native;

  /// Android створив, змінив або забрав поверхню.
  Future<void> surface(WidgetTester tester, int id) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('surface', {'id': id, 'width': 1920, 'height': 1080}),
      ),
      (_) {},
    );
    await tester.pump();
  }

  Future<void> start(WidgetTester tester) async {
    engine = _Engine();
    video = TvVideo(engine);
    native = [];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      native.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final started = video.start();
    await tester.pump();
    await surface(tester, 7);
    await started;
  }

  Iterable<Object?> released() =>
      native.where((c) => c.method == 'release').map((c) => c.arguments);

  testWidgets('декодер виводить кадри просто на поверхню', (tester) async {
    await start(tester);
    expect(engine.values, containsPair('wid', '7'));
    expect(engine.values, containsPair('vo', 'mediacodec_embed'));
    expect(engine.values, containsPair('hwdec', 'mediacodec'));
    expect(engine.values, containsPair('vid', 'auto'));

    engine.frames.add(const Size(1920, 800));
    await tester.pump();
    expect(native.last.arguments, {'width': 1920, 'height': 800});
    await video.dispose();
  });

  testWidgets('без апаратного декодера малює mpv', (tester) async {
    await start(tester);
    engine.changed();
    await tester.pump();
    expect(engine.values, containsPair('vo', 'mediacodec_embed'));

    engine.values['vid'] = 'no';
    engine.changed();
    await tester.pump();
    expect(engine.values, containsPair('vo', 'gpu'));
    expect(engine.values, containsPair('vid', 'auto'));
    await video.dispose();
  });

  testWidgets('субтитри-зображення вмикають малювання лише на свій час', (
    tester,
  ) async {
    await start(tester);
    video.drawsSubtitles = true;
    await tester.pump();
    expect(engine.values, containsPair('vo', 'gpu'));
    video.drawsSubtitles = false;
    await tester.pump();
    expect(engine.values, containsPair('vo', 'mediacodec_embed'));
    await video.dispose();
  });

  testWidgets('поверхню звільнено, коли mpv її вже не має', (tester) async {
    await start(tester);
    await surface(tester, 0);
    expect(engine.values, containsPair('vo', 'null'));
    expect(released(), [7]);

    await surface(tester, 9);
    expect(engine.values, containsPair('wid', '9'));
    expect(engine.values, containsPair('vo', 'mediacodec_embed'));

    await video.dispose();
    expect(engine.values, containsPair('vo', 'null'));
    expect(released(), [7, 9]);
    expect(native.last.method, 'remove');
  });

  testWidgets('згорнутий застосунок ставить відео на паузу', (tester) async {
    await start(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(engine.playing, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(engine.playing, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await video.dispose();
  });
}

class _Engine implements VideoEngine {
  final values = <String, String>{};
  final frames = StreamController<Size>.broadcast();
  late final VoidCallback changed;

  @override
  bool playing = true;

  @override
  Future<String> get(String property) async => values[property] ?? '';

  @override
  Future<void> set(String property, String value) async =>
      values[property] = value;

  @override
  Future<void> observe(String property, VoidCallback onChange) async =>
      changed = onChange;

  @override
  Future<void> pause() async => playing = false;

  @override
  Stream<bool> get playingChanges => const Stream.empty();

  @override
  Stream<Size> get frameSizes => frames.stream;
}
