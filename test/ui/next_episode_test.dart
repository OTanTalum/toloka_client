import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/torrent/torrent_player.dart';
import 'package:toloka_client/ui/common/theme.dart';
import 'package:toloka_client/ui/player/next_episode.dart';

const TorrentVideo video = (
  index: 2,
  name: 'Show.S01E02.mkv',
  path: 'Show/Show.S01E02.mkv',
  size: 1000,
);
const _length = Duration(minutes: 40);

void main() {
  late List<TorrentVideo> played;
  late NextEpisode next;

  setUp(() {
    played = [];
    next = NextEpisode(onPlay: played.add)..prepare(video);
  });
  tearDown(() => next.dispose());

  void left(int seconds, {double rate = 1}) =>
      next.update(_length - Duration(seconds: seconds), _length, rate);

  Future<void> show(WidgetTester tester, {Size size = const Size(400, 500)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Scaffold(body: NextEpisodeOverlay(next: next)),
      ),
    );
  }

  test('пропонує лише наприкінці й ховається після перемотування назад', () {
    next.update(Duration.zero, Duration.zero, 1);
    left(31);
    expect(next.offered, isFalse);
    left(30);
    expect(next.offered, isTrue);
    left(600);
    expect(next.offered, isFalse);
  });

  test('відлік зважає на швидкість', () {
    left(20, rate: 2);
    expect(next.seconds, 10);
  });

  test('вмикає одну серію, коли відео закінчилося', () {
    left(0);
    next.finish();
    next.finish();
    left(0);
    expect(played, [video]);
    expect(next.loading, isTrue);
  });

  test('обрив посеред відео нічого не вмикає', () {
    left(600);
    next.finish();
    expect(played, isEmpty);
  });

  test('без наступної серії мовчить', () {
    next.prepare(null);
    left(5);
    expect(next.offered, isFalse);
    next.finish();
    expect(played, isEmpty);
  });

  test('відмова діє до кінця цього відео', () {
    left(20);
    next.decline();
    left(10);
    expect(next.offered, isFalse);
    next.finish();
    expect(played, isEmpty);
    next.prepare(video);
    left(10);
    expect(next.offered, isTrue);
  });

  test('після трьох серій поспіль чекає відповіді', () {
    void watch() {
      next.prepare(video);
      left(0);
      next.finish();
    }

    for (var i = 0; i < 4; i++) {
      watch();
    }
    expect(played, hasLength(3));
    expect(next.asking, isTrue);
    next.playNow();
    expect(played, hasLength(4));
    watch();
    expect(played, hasLength(5));
  });

  testWidgets('кнопки вмикають серію або відмовляються', (tester) async {
    await show(tester);
    expect(find.text('Увімкнути'), findsNothing);
    left(12);
    await tester.pump();
    expect(find.text('Наступна серія через 12 с'), findsOne);
    expect(find.text('Сезон 1, серія 2'), findsOne);
    await tester.tap(find.text('Не вмикати'));
    await tester.pump();
    expect(find.text('Увімкнути'), findsNothing);

    next.prepare(video);
    left(12);
    await tester.pump();
    await tester.tap(find.text('Увімкнути'));
    await tester.pump();
    expect(played, [video]);
    expect(find.textContaining('Вмикаємо наступну серію'), findsOne);
  });

  testWidgets('картка вміщується на телефоні боком із великим текстом', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    left(12);
    await show(tester, size: const Size(640, 340));
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.byType(Material).last).dy, greaterThan(0));
  });
}
