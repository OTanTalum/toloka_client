import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/together/room_follower.dart';
import 'package:toloka_client/together/room_session.dart';
import 'package:toloka_client/ui/common/device.dart';
import 'package:toloka_client/ui/common/theme.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/together/player_room.dart';
import 'package:toloka_client/ui/together/room_overlay.dart';
import 'package:toloka_client/ui/together/room_panel.dart';
import 'package:toloka_client/ui/together/room_providers.dart';
import 'package:toloka_client/ui/together/share.dart';

import '../together/fake_room.dart';
import 'pump_app.dart';

/// Відео, готове грати.
class _Video implements RoomVideo {
  @override
  Duration position = Duration.zero;
  @override
  Duration get duration => const Duration(hours: 2);
  @override
  Duration get buffered => duration;
  @override
  bool playing = false;
  @override
  bool get buffering => false;
  @override
  bool get completed => false;
  @override
  Future<void> play() async => playing = true;
  @override
  Future<void> pause() async => playing = false;
  @override
  Future<void> seek(Duration position) async => this.position = position;
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<({bool seeking, bool full})> probe() async =>
      (seeking: false, full: true);
}

void main() {
  setUpAll(
    () => (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load(),
  );

  late FakeRoom server;
  late PlayerRoom room;
  late _Video video;
  final shared = <String>[];

  /// Шифрування йде поза годинником тесту.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  /// Сеанс повторює невдалий запит за справжнім годинником.
  Future<void> retry(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1600)),
    );
    await settle(tester);
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 800),
    bool tv = false,
    double textScale = 1,
    List<String> names = const ['Оля', 'Тарас'],
    void Function(FakeRoom server)? prepare,
    Widget Function(PlayerRoom room)? child,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final database = memoryDatabase();
    addTearDown(database.close);
    shared.clear();
    server = FakeRoom(names: names);
    prepare?.call(server);
    video = _Video();
    room = PlayerRoom(isAway: () => false)..attach(video);
    final session = await tester.runAsync(server.join);
    room.enter(session!);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          isTvProvider.overrideWithValue(tv),
          roomServerProvider.overrideWith(
            (_) => (call: server.call, url: Uri.parse('http://a.test:8787')),
          ),
          textSharerProvider.overrideWithValue((text) async {
            shared.add(text);
            return true;
          }),
        ],
        child: MaterialApp(
          theme: appTheme(tv: tv),
          home: Scaffold(
            body:
                child?.call(room) ??
                RoomPanel(room: room, onStart: () async => null),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    room.dispose();
    server
      ..problem = RoomProblem.offline
      ..push();
    await settle(tester);
    await tester.pump(const Duration(seconds: 5));
  }

  Widget overlay(PlayerRoom room) => RoomOverlay(room: room);

  testWidgets('панель показує цифри, глядачів і надсилає посилання', (
    tester,
  ) async {
    await show(
      tester,
      prepare: (s) => s.members = {
        2: {'state': 'loading', 'ready': false, 'progress': 40},
      },
    );
    expect(find.text('482 913'), findsOne);
    expect(find.text('Оля (ви)'), findsOne);
    expect(find.text('фільм завантажується · 40%'), findsOne);
    await tester.tap(find.text('Надіслати посилання'));
    await settle(tester);
    expect(
      shared.single,
      'Дивімося разом «Дюна»: http://a.test:8787/watch#${server.secret.text}',
    );
    await close(tester);
  });

  testWidgets('коли хтось завис, видно хто, а згодом можна не чекати', (
    tester,
  ) async {
    await show(
      tester,
      child: overlay,
      prepare: (s) => s
        ..playing = true
        ..waitSince = s.now - 2000
        ..members = {
          2: {'state': 'stalled', 'ready': false, 'progress': 30},
        },
    );
    expect(find.text('Тарас: відео не встигає завантажитися'), findsOne);
    expect(find.text('Не чекати'), findsNothing);
    server.now += 10000;
    await settle(tester);
    await tester.tap(find.text('Не чекати'));
    await settle(tester);
    expect(server.commands.last['kind'], 'skip');
    server
      ..running = true
      ..push();
    await settle(tester);
    expect(find.text('Не чекати'), findsNothing);
    expect(video.playing, isTrue);
    await close(tester);
  });

  testWidgets('дії інших і втрату зв’язку пояснено словами', (tester) async {
    await show(tester, child: overlay);
    await tester.runAsync(() => server.event('seek'));
    await settle(tester);
    expect(find.text('Тарас: перемотування на 1:02:10'), findsOne);
    server
      ..problem = RoomProblem.offline
      ..push();
    await retry(tester);
    expect(find.textContaining('Немає зв’язку з іншими'), findsOne);
    // Доки зв'язку немає, пауза діє лише тут.
    await room.follower!.play();
    expect(video.playing, isTrue);
    server
      ..problem = RoomProblem.notFound
      ..push();
    await retry(tester);
    expect(room.active, isFalse);
    expect(find.textContaining('Спільний перегляд завершено'), findsOne);
    await close(tester);
  });

  testWidgets('чуже посилання спершу питає', (tester) async {
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('toloka_client/links');
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await pumpApp(
      tester,
      overrides: [
        roomServerProvider.overrideWith(
          (_) => (
            call: (path, body, {required timeout}) async {
              calls.add(path);
              throw const RoomException(RoomProblem.notFound);
            },
            url: Uri.parse('http://a.test:8787'),
          ),
        ),
      ],
    );
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('open', 'kinotoloka://watch/${FakeRoom().secret.text}'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Вас кличуть'), findsOne);
    expect(
      Focus.of(tester.element(find.text('Скасувати'))).hasPrimaryFocus,
      isTrue,
    );
    expect(calls, isEmpty);
    await tester.tap(find.text('Приєднатися'));
    await settle(tester);
    expect(calls, ['/v2/rooms/join']);
    expect(find.textContaining('перегляд уже завершено'), findsOne);
    expect(find.text('Спробувати ще'), findsOne);
  });

  for (final (size, tv, scale) in const [
    (Size(320, 568), false, 1.6),
    (Size(832, 384), false, 1.3),
    (Size(320, 180), false, 1.0),
    (Size(960, 540), true, 1.0),
  ]) {
    testWidgets('усе вміщується: $size, шрифт $scale', (tester) async {
      final names = ['Оля', 'Дуже довге ім’я глядача', 'Лис', 'Сова', 'Кіт'];
      await show(
        tester,
        size: size,
        tv: tv,
        textScale: scale,
        names: names,
        child: overlay,
        prepare: (s) => s
          ..playing = true
          ..waitSince = s.now - 20000
          ..members = {
            for (var i = 2; i <= names.length; i++)
              i: {'state': 'stalled', 'ready': false, 'progress': 30},
          },
      );
      expect(find.text('І ще 1'), findsOne);
      expect(tester.takeException(), isNull);
      await close(tester);
      await show(tester, size: size, tv: tv, textScale: scale, names: names);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }
}
