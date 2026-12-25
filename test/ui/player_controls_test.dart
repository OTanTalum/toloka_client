import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:toloka_client/storage/subtitle_settings.dart';
import 'package:toloka_client/torrent/subtitle_tracks.dart';
import 'package:toloka_client/ui/common/theme.dart';
import 'package:toloka_client/ui/player/next_episode.dart';
import 'package:toloka_client/ui/player/player_controls.dart';
import 'package:toloka_client/ui/player/subtitle_overlay.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/together/player_room.dart';

import 'fake_player.dart';
import 'fake_subtitles.dart';
import 'pump_app.dart';

void main() {
  // Стандартний шрифт тестів значно ширший за справжній.
  setUpAll(
    () => (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load(),
  );

  // Плеєр має власні таймери й індикатори, pumpAndSettle їх не дочекався б.
  Future<void> wait(WidgetTester tester, int milliseconds) async {
    await tester.pump();
    await tester.pump(Duration(milliseconds: milliseconds));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<NextEpisode> show(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    mockDeviceLevels(tester);
    final database = memoryDatabase();
    addTearDown(database.close);
    final subtitles = PlayerSubtitles(
      FakeSubtitleEngine([subtitleTrack(1, lang: 'ukr', selected: true)]),
    );
    addTearDown(subtitles.dispose);
    await subtitles.refresh(const SubtitleSettings());
    final next = NextEpisode(onPlay: (_) {});
    final room = PlayerRoom(isAway: () => false);
    addTearDown(room.dispose);
    addTearDown(next.dispose);
    final status = ValueNotifier('Завантажено 23%');
    addTearDown(status.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          serverUrlProvider.overrideWith((_) => Uri.parse('http://a.test')),
        ],
        child: MaterialApp(
          theme: appTheme(),
          home: PlayerFrame(
            title: 'Дуже довга назва серіалу, яка не вміщується',
            status: status,
            child: PlayerControls(
              video: FakeVideo(fakePlayer(subtitle: 'Репліка')),
              subtitles: subtitles,
              next: next,
              room: room,
              onStartRoom: () async => null,
              title: 'Дуже довга назва серіалу, яка не вміщується',
              status: status,
            ),
          ),
        ),
      ),
    );
    await wait(tester, 100);
    return next;
  }

  /// Зупиняє таймери плеєра.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<void> touch(WidgetTester tester) async {
    await tester.tapAt(tester.getCenter(find.byType(Video)));
    await wait(tester, 400);
  }

  final subtitle = find.byType(SubtitleText);

  testWidgets('телефон боком віддає відео весь екран', (tester) async {
    await show(tester, size: const Size(832, 384));
    expect(tester.getSize(find.byType(Video)), const Size(832, 384));
    expect(find.byType(BackButton), findsNothing);
    await touch(tester);
    expect(find.byType(BackButton), findsOne);
    expect(find.text('Завантажено 23%'), findsOne);
    await close(tester);
  });

  testWidgets('субтитри піднімаються над кнопками й повертаються', (
    tester,
  ) async {
    await show(tester, size: const Size(832, 384));
    final hidden = tester.getRect(subtitle).bottom;
    await touch(tester);
    final buttons = tester.getRect(find.byType(MaterialPositionIndicator)).top;
    expect(tester.getRect(subtitle).bottom, lessThan(buttons));
    // Керування ховається саме.
    await wait(tester, 5000);
    expect(find.byType(MaterialPositionIndicator), findsNothing);
    await wait(tester, 300);
    expect(tester.getRect(subtitle).bottom, hidden);
    await close(tester);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(360, 740), 1.6),
    (Size(640, 320), 1.3),
    (Size(832, 384), 1.0),
    (Size(800, 1280), 1.0),
    (Size(1280, 800), 1.3),
  ]) {
    testWidgets('керування вміщується: $size, шрифт $scale', (tester) async {
      final next = await show(tester, size: size, textScale: scale);
      next
        ..prepare((index: 1, name: 'S01E02.mkv', path: 'x', size: 1))
        ..update(const Duration(seconds: 80), const Duration(seconds: 100), 1);
      await touch(tester);
      await wait(tester, 600);
      final screen = Offset.zero & size;
      for (final finder in [
        find.byTooltip('Субтитри'),
        find.byType(MaterialFullscreenButton),
        find.text('Увімкнути'),
        find.text('Не вмикати'),
      ]) {
        final rect = tester.getRect(finder);
        expect(screen.expandToInclude(rect), screen, reason: '$finder');
      }
      // Картка не закриває часу й кнопки повного екрана.
      expect(
        tester.getRect(find.text('Не вмикати')).bottom,
        lessThan(tester.getRect(find.byType(MaterialFullscreenButton)).top),
      );
      await close(tester);
    });
  }
}
