import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/storage/subtitle_settings.dart';
import 'package:toloka_client/torrent/subtitle_tracks.dart';
import 'package:toloka_client/ui/common/theme.dart';
import 'package:toloka_client/ui/player/subtitle_overlay.dart';
import 'package:toloka_client/ui/player/subtitle_panel.dart';
import 'package:toloka_client/ui/providers.dart';

import 'fake_subtitles.dart';
import 'pump_app.dart';

void main() {
  late LibraryStore store;

  Future<PlayerSubtitles> open(
    WidgetTester tester,
    List<Map<String, Object?>> tracks, {
    Size size = const Size(400, 1600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final database = memoryDatabase();
    addTearDown(database.close);
    store = LibraryStore(database);
    final subtitles = PlayerSubtitles(FakeSubtitleEngine(tracks));
    addTearDown(subtitles.dispose);
    await subtitles.refresh(const SubtitleSettings());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp(
          theme: appTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSubtitlePanel(context, subtitles: subtitles),
              child: const Text('відкрити'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('відкрити'));
    await tester.pumpAndSettle();
    return subtitles;
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('доріжка й вигляд діють одразу та зберігаються', (tester) async {
    final subtitles = await open(tester, [
      subtitleTrack(1, lang: 'eng', selected: true),
      subtitleTrack(2, lang: 'ukr'),
    ]);
    await tap(tester, 'Українська');
    expect(subtitles.selected?.id, '2');
    await tap(tester, 'Великий');
    await tap(tester, 'Жовтий');
    await tap(tester, 'Без фону');
    final preview = tester.widget<SubtitleText>(find.byType(SubtitleText));
    expect(preview.settings.color, SubtitleColor.yellow);

    var saved = await store.subtitleSettings();
    expect(saved.choice?.language, 'uk');
    expect(saved.size, SubtitleSize.large);
    expect(saved.background, SubtitleBackground.outline);

    await tap(tester, 'Скинути');
    await tap(tester, 'Вимкнено');
    expect(subtitles.selected, isNull);
    saved = await store.subtitleSettings();
    expect(saved.off, isTrue);
    expect(saved.hasDefaultLook, isTrue);
  });

  testWidgets('затримка змінюється кроками й скидається', (tester) async {
    final subtitles = await open(tester, [
      subtitleTrack(1, lang: 'ukr', selected: true),
    ]);
    await tap(tester, '+1');
    await tap(tester, '−0,1');
    expect(subtitles.delay, const Duration(milliseconds: 900));
    expect(find.text('+0,9 с — пізніше, ніж у файлі'), findsOneWidget);
    await tap(tester, 'Прибрати затримку');
    expect(find.text('Як у файлі'), findsOneWidget);
  });

  testWidgets('для субтитрів-зображень немає кольору й фону', (tester) async {
    await open(tester, [
      subtitleTrack(1, codec: 'hdmv_pgs_subtitle', selected: true),
    ]);
    expect(find.text('Розмір'), findsOneWidget);
    expect(find.text('Колір'), findsNothing);
    expect(find.byType(SubtitleText), findsNothing);
  });

  testWidgets('видно, що файли субтитрів ще качаються', (tester) async {
    final subtitles = await open(tester, []);
    expect(find.text('До цього відео немає субтитрів.'), findsOneWidget);
    subtitles.loading = true;
    await tester.pumpAndSettle();
    expect(find.textContaining('Завантажуємо файли'), findsOneWidget);
  });

  testWidgets('довгий список згорнуто, українська перша', (tester) async {
    await open(tester, [
      for (var i = 1; i <= 20; i++)
        subtitleTrack(i, title: 'Мова $i', selected: i == 15),
      subtitleTrack(21, lang: 'ukr'),
    ]);
    expect(find.text('Українська'), findsOneWidget);
    expect(find.text('Мова 15'), findsOneWidget);
    expect(find.text('Мова 14'), findsNothing);
    await tap(tester, 'Ще 14');
    expect(find.text('Мова 14'), findsOneWidget);
  });

  testWidgets('панель працює з пульта', (tester) async {
    final subtitles = await open(tester, [
      subtitleTrack(1, lang: 'ukr', selected: true),
      subtitleTrack(2, lang: 'eng'),
    ], size: const Size(960, 540));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(subtitles.selected?.id, '2');
    // Донизу: рядок затримки, далі розмір.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(subtitles.delay, isNot(Duration.zero));
  });

  testWidgets('вигляд можна змінити в налаштуваннях без відео', (tester) async {
    await pumpApp(tester, size: const Size(400, 1600));
    await openTab(tester, 'Налаштування');
    await openTab(tester, 'Субтитри');
    expect(find.text('Доріжка'), findsNothing);
    await tap(tester, 'Великий');
    expect(
      tester.widget<SubtitleText>(find.byType(SubtitleText)).settings.size,
      SubtitleSize.large,
    );
  });

  testWidgets('репліка стоїть у кадрі, а не внизу екрана', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: SubtitleFrame(
          text: 'Перший\n\nДругий',
          settings: SubtitleSettings(),
        ),
      ),
    );
    expect(find.text('Перший\nДругий'), findsOneWidget);
    // Кадр 400×225 посередині екрана закінчується на 512.
    expect(tester.getBottomLeft(find.byType(SubtitleText)).dy, closeTo(503, 2));
  });
}
