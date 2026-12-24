import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/ui/poster_image.dart';
import 'package:toloka_client/ui/start_page.dart';
import 'package:toloka_client/ui/theme.dart';
import 'package:toloka_client/ui/tiles.dart';
import 'package:toloka_client/ui/title_page.dart';
import 'package:toloka_client/ui/tv_layout.dart';

import 'pump_app.dart';

WatchEntry sintel({required int minute}) {
  final group = groupReleases(demoReleases)
      .firstWhere((g) => g.name == 'Sintel');
  return WatchEntry(
    group: group,
    release: group.releases.single,
    fileName: 'S01E01.mkv',
    position: Duration(minutes: minute),
    duration: const Duration(minutes: 100),
    watchedAt: DateTime(2026, 12, 20),
  );
}

void main() {
  test('мініатюра TMDB замінюється великим постером', () {
    expect(
      '${largePoster(Uri.parse('https://image.tmdb.org/t/p/w92/a.jpg'))}',
      'https://image.tmdb.org/t/p/w500/a.jpg',
    );
    final other = Uri.parse('https://example.com/t/p/w92/a.jpg');
    expect(largePoster(other), other);
  });

  testWidgets('головна має банер і ряди без введення тексту', (tester) async {
    await pumpApp(tester);
    expect(find.byType(HomeBanner), findsOneWidget);
    expect(find.text('Нові фільми'), findsOneWidget);
    expect(find.text('Нові серіали'), findsOneWidget);
    expect(find.text('Нове в 4K'), findsOneWidget);
    expect(find.text('З українським дубляжем'), findsOneWidget);
    expect(find.text('Продовжити перегляд'), findsNothing);
  });

  testWidgets('перемикач лишає на головній лише серіали', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Серіали'));
    await tester.pumpAndSettle();
    expect(find.text('Нові фільми'), findsNothing);
    expect(
      tester
          .widgetList<PosterTile>(find.byType(PosterTile))
          .map((t) => t.group.name)
          .toSet(),
      {'Чорнобиль'},
    );
  });

  testWidgets('банер бере новинку з широким зображенням', (tester) async {
    final wide = await tester.runAsync(() => _image(16, 9));
    final tall = await tester.runAsync(() => _image(9, 16));
    await pumpApp(
      tester,
      sources: [_WithArtwork()],
      images: (url) => _Ready(url.path == '/dune2-4k.jpg' ? wide! : tall!),
    );
    final banner = find.byType(HomeBanner);
    expect(
      find.descendant(of: banner, matching: find.text('Дюна: Частина друга')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: banner, matching: find.byType(PosterImage)),
      findsNothing,
    );
  });

  testWidgets('прокручений вміст не видно під годинником', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 40);
    await pumpApp(tester, size: const Size(360, 740));
    double alpha() => tester
        .widgetList<ColoredBox>(
          find.descendant(
            of: find.byType(IgnorePointer),
            matching: find.byType(ColoredBox),
          ),
        )
        .firstWhere((b) => b.color.withValues(alpha: 1) == AppColors.background)
        .color
        .a;
    expect(alpha(), 0);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(alpha(), 1);
  });

  testWidgets('довге слово на плитці без зображення не рветься', (
    tester,
  ) async {
    await pumpApp(tester, sources: [_LongName()], size: const Size(360, 740));
    final text = find.descendant(
      of: find.byType(PosterTile),
      matching: find.descendant(
        of: find.byType(PosterImage),
        matching: find.text('Відтворювачі'),
      ),
    );
    expect(tester.getSize(text.first).height, lessThan(30));
  });

  testWidgets('без мережі головна показує збережене', (tester) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    await pumpApp(tester, database: db);
    await db.customStatement('UPDATE cached_lists SET fetched_at = 0');
    await pumpApp(tester, database: db, sources: [FakeAccount()]);
    expect(find.text('Тест: потрібен вхід'), findsOneWidget);
    expect(find.byType(HomeBanner), findsOneWidget);
  });

  testWidgets('сторінка з головної дошукує решту роздач', (tester) async {
    await pumpApp(tester, sources: [_OnlyFirst()]);
    await tester.tap(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    expect(find.byType(ReleaseRow), findsNWidgets(4));
  });

  testWidgets('плитки з однаковою назвою відрізняє рік', (tester) async {
    await pumpApp(tester);
    await search(tester, 'дюна dune');
    expect(find.text('2021'), findsOneWidget);
    expect(find.text('1984'), findsOneWidget);
  });

  testWidgets('скріншоти відкриваються на весь екран і гортаються', (
    tester,
  ) async {
    await pumpApp(tester, sources: [const FakeScreenshots()]);
    await tester.tap(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    expect(find.text('Скріншоти'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Скріншот 2 з 3'));
    await tester.pumpAndSettle();
    expect(find.text('2 з 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('3 з 3'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(500, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('2 з 3'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TitlePage), findsOneWidget);
  });

  testWidgets('без скріншотів блок не з’являється', (tester) async {
    await pumpApp(tester, sources: [const FakeScreenshots()]);
    await search(tester, 'sintel');
    await tester.tap(find.byType(PosterTile));
    await tester.pumpAndSettle();
    expect(find.text('Скріншоти'), findsNothing);
  });

  testWidgets('обране з’являється в «Моє» і прибирається', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('В обране'));
    await tester.pumpAndSettle();
    expect(find.text('В обраному'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await openTab(tester, 'Моє');
    expect(find.text('Обране'), findsOneWidget);

    await tester.tap(find.byType(PosterTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('В обраному'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Обране'), findsNothing);
  });

  testWidgets('незавершений перегляд продовжується з того самого файлу', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    await LibraryStore(db).saveEntry(sintel(minute: 40));
    await pumpApp(tester, database: db);
    expect(find.text('Продовжити перегляд'), findsOneWidget);
    expect(find.text('1 год 0 хв до кінця'), findsOneWidget);
    await tester.tap(find.byType(WideTile));
    await tester.pumpAndSettle();
    // Список серій пропущено, одразу запускається файл.
    expect(find.text('S01E01.mkv'), findsNothing);
    expect(find.textContaining('Недостатньо місця'), findsOneWidget);
  });

  testWidgets('завершене лише в історії, історію можна очистити', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    await LibraryStore(db).saveEntry(sintel(minute: 99));
    await pumpApp(tester, database: db);
    expect(find.text('Продовжити перегляд'), findsNothing);
    await openTab(tester, 'Моє');
    expect(find.text('Історія'), findsOneWidget);
    await tester.tap(find.text('Очистити історію'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Очистити'));
    await tester.pumpAndSettle();
    expect(find.text('Історія'), findsNothing);
  });

  testWidgets('меню знизу на телефоні й збоку на планшеті', (tester) async {
    await pumpApp(tester, size: const Size(360, 740));
    expect(find.byType(NavigationBar), findsOneWidget);
    await pumpApp(tester, size: const Size(1280, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('«Назад» веде з розділу на головну', (tester) async {
    await pumpApp(tester);
    await openTab(tester, 'Моє');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HomeBanner), findsOneWidget);
  });

  group('телевізор', () {
    const size = Size(960, 540);
    Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    testWidgets('від головної до перегляду лише пультом', (tester) async {
      await pumpApp(tester, size: size, tv: true);
      expect(find.byType(TvShell), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(TitlePage), findsOneWidget);
      // Після відкриття фокус уже на «Дивитися».
      await press(tester, LogicalKeyboardKey.select);
      expect(find.textContaining('Не вдалося отримати торент'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TitlePage), findsOneWidget);
    });

    testWidgets('меню розкривається під фокусом і відкриває розділ', (
      tester,
    ) async {
      await pumpApp(tester, size: size, tv: true);
      expect(find.text('Моє'), findsNothing);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(find.text('Моє'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await press(tester, LogicalKeyboardKey.arrowUp);
      }
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Моє'), findsNothing);
    });

    testWidgets('з поля пошуку фокус переходить до результатів', (
      tester,
    ) async {
      await pumpApp(tester, size: size, tv: true);
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      await search(tester, 'sintel');
      for (var i = 0; i < 3; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(TitlePage), findsOneWidget);
    });

    testWidgets('замість браузера показує QR-код', (tester) async {
      await pumpApp(tester, size: size, tv: true);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Інші дії').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Відкрити сторінку'));
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
    });
  });
}

Future<ui.Image> _image(int width, int height) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint());
  return recorder.endRecording().toImage(width, height);
}

/// Уже розкодоване зображення.
class _Ready extends ImageProvider<_Ready> {
  const _Ready(this.image);

  final ui.Image image;

  @override
  Future<_Ready> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Ready key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
        SynchronousFuture(ImageInfo(image: image.clone())),
      );
}

class _WithArtwork extends DemoSource implements ArtworkSource {
  @override
  Future<Artwork> findArtwork(
    Release release, {
    required CancelSignal cancel,
  }) async => (poster: null, wide: Uri.https('a.test', '/${release.id}.jpg'));
}

class _LongName extends DemoSource {
  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async =>
      SourcePage([
        describeRelease(
          id: '1',
          source: DemoSource.sourceId,
          title: 'Відтворювачі (2025) 1080p',
          sourceUrl: Uri.https('a.test'),
        ),
      ]);
}

/// Новинки знають лише одну роздачу фільму, пошук — усі.
class _OnlyFirst extends DemoSource {
  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async =>
      SourcePage([demoReleases.first]);
}
