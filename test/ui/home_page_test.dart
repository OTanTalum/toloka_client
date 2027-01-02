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
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/ui/common/catalog_tile.dart';
import 'package:toloka_client/ui/common/poster_image.dart';
import 'package:toloka_client/ui/common/theme.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/common/tv_layout.dart';
import 'package:toloka_client/ui/home/home_state.dart';
import 'package:toloka_client/ui/home/start_page.dart';
import 'package:toloka_client/ui/player/player_page.dart';
import 'package:toloka_client/ui/search/catalog_page.dart';
import 'package:toloka_client/ui/title/missing_notice.dart';
import 'package:toloka_client/ui/title/person_page.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import '../sources/fake_http.dart';
import 'fake_tmdb.dart';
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

  testWidgets('фільм під двома назвами — одна плитка, і номер зберігається', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final seen = <Uri>[];
    Future<void> open() async {
      await pumpApp(
        tester,
        sources: [_TwoNames()],
        tmdb: fakeTmdb(seen: seen),
        database: db,
      );
      await tester.pumpAndSettle(const Duration(seconds: 1));
    }

    await open();
    expect(find.text('Арракіс'), findsNothing);
    final asked = seen.length;
    expect(asked, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
    // Збережений номер діє вже з першого кадру, без нових запитів.
    final store = LibraryStore(db);
    expect((await store.catalogIds()).values, everyElement('film:1'));
    await open();
    expect(find.text('Арракіс'), findsNothing);
  });

  testWidgets('головна має банер і ряди без введення тексту', (tester) async {
    await pumpApp(tester);
    expect(find.byType(HomeBanner), findsOneWidget);
    expect(find.text('Останні релізи: фільми'), findsOneWidget);
    expect(find.text('Останні релізи: серіали'), findsOneWidget);
    expect(find.text('Нове в 4K'), findsOneWidget);
    expect(find.text('З українським дубляжем'), findsOneWidget);
    expect(find.text('Продовжити перегляд'), findsNothing);
  });

  testWidgets('перемикач лишає на головній лише серіали', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Серіали'));
    await tester.pumpAndSettle();
    expect(find.text('Останні релізи: фільми'), findsNothing);
    expect(
      tester
          .widgetList<PosterTile>(find.byType(PosterTile))
          .map((t) => t.group.name)
          .toSet(),
      {'Чорнобиль'},
    );
  });

  testWidgets('тренди TMDB окремо для фільмів і серіалів', (tester) async {
    final seen = <Uri>[];
    await pumpApp(tester, tmdb: fakeTmdb(seen: seen, trending: true));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    Finder rail(String title) => find.ancestor(
      of: find.text(title),
      matching: find.byType(TileRail),
    );
    Set<String> titles(String title) => tester
        .widgetList<CatalogTile>(
          find.descendant(
            of: rail(title),
            matching: find.byType(CatalogTile),
          ),
        )
        .map((t) => t.title.title)
        .toSet();
    expect(titles('У тренді: фільми'), {'Дюна', 'Вонка'});
    expect(titles('У тренді: серіали'), {'Чорнобиль', 'Тіні', 'Хвиля'});
    // Фільму, якого немає на трекерах, не сплутати з доступним.
    expect(
      find.descendant(
        of: rail('У тренді: фільми'),
        matching: find.byIcon(Icons.lock),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: rail('Останні релізи: фільми'),
        matching: find.text('Демо'),
      ),
      findsWidgets,
    );

    await tester.tap(find.widgetWithText(ChoiceChip, 'Серіали'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('У тренді: фільми'), findsNothing);
    expect(find.text('У тренді: серіали'), findsOneWidget);
  });

  testWidgets('популярне за рік у жанрах вантажиться під час гортання', (
    tester,
  ) async {
    final seen = <Uri>[];
    await pumpApp(
      tester,
      size: const Size(400, 900),
      tmdb: fakeTmdb(seen: seen, trending: true, genres: true),
    );
    Future<void> settle() async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    List<String?> asked(String type) => [
      for (final uri in seen)
        if (uri.path == '/3/discover/$type')
          uri.queryParameters['with_genres'] ??
              uri.queryParameters['with_keywords'],
    ];
    Future<void> showAll() async {
      for (final genre in HomeGenre.values) {
        await tester.ensureVisible(
          find.text(genre.title, skipOffstage: false),
        );
        await settle();
      }
    }

    await settle();
    expect(asked('movie'), isNot(contains('878')));
    await showAll();
    expect(asked('movie'), unorderedEquals(['53', '35', '18', '27', '878']));
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Популярна фантастика'),
          matching: find.byType(TileRail),
        ),
        matching: find.byType(CatalogTile),
      ),
      findsWidgets,
    );

    // Повний список має ті самі умови й порядок.
    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('Популярна фантастика'),
          matching: find.byType(TileRail),
        ),
        matching: find.widgetWithText(TextButton, 'Більше'),
      ),
    );
    await settle();
    expect(
      tester.widget<CatalogGrid>(find.byType(CatalogGrid)).query,
      HomeGenre.fantastic.query(TitleKind.film),
    );
    await settle();
  });

  test('трилери й жахи серед серіалів знаходить ключове слово', () {
    for (final genre in [HomeGenre.thriller, HomeGenre.horror]) {
      final query = genre.query(TitleKind.series);
      expect(query.genres, isEmpty);
      expect(query.keywords, hasLength(1));
    }
    expect(HomeGenre.comedy.query(TitleKind.series).genres, {35});
  });

  testWidgets('тренди видно, навіть коли трекери не відповіли', (tester) async {
    await pumpApp(
      tester,
      sources: [FakeAccount()],
      tmdb: fakeTmdb(trending: true),
    );
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.text('У тренді: фільми'), findsOneWidget);
    expect(find.text('Тест: потрібен вхід'), findsOneWidget);
    expect(find.text('Тут з’являться новинки'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Серіали'), findsOneWidget);
  });

  testWidgets('банер бере новинку з широким зображенням', (tester) async {
    final wide = await tester.runAsync(() => _image(320, 180));
    final tall = await tester.runAsync(() => _image(180, 320));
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

  testWidgets('на планшеті ряд скріншотів не заходить на постер', (
    tester,
  ) async {
    for (final size in const [Size(800, 1280), Size(1280, 800)]) {
      await pumpApp(tester, size: size, sources: [const FakeScreenshots()]);
      await search(tester, 'dune 2021');
      await tester.tap(find.byType(PosterTile).first);
      await tester.pumpAndSettle();
      final page = find.byType(TitlePage);
      Rect rect(Type type) => tester.getRect(
        find.descendant(of: page, matching: find.byType(type)).first,
      );
      final rail = rect(TileRail);
      expect(rail.top, greaterThanOrEqualTo(rect(PosterImage).bottom));
      expect((rail.left, rail.right), (0, size.width));
    }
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

  testWidgets('актор веде до своїх фільмів, доступні можна відкрити', (
    tester,
  ) async {
    await pumpApp(tester, tmdb: fakeTmdb());
    // Паузи між запитами минають лише разом із часом тесту.
    Future<void> wait() async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    await wait();
    expect(find.text('Актори'), findsOneWidget);
    await tester.tap(find.text('Timothée Chalamet'));
    await tester.pumpAndSettle();
    await wait();
    expect(find.text('4K'), findsOneWidget);
    expect(find.byIcon(Icons.lock), findsOneWidget);

    await tester.tap(find.text('Вонка').last);
    await tester.pumpAndSettle();
    await wait();
    expect(find.text('Подивитися поки не можна'), findsOneWidget);
    expect(find.text('Дивитися'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(PersonPage), findsOneWidget);
    await tester.tap(
      find
          .descendant(of: find.byType(PersonPage), matching: find.text('Дюна'))
          .last,
    );
    await tester.pumpAndSettle();
    await wait();
    expect(find.byType(PersonPage), findsNothing);
    expect(find.byType(ReleaseRow), findsWidgets);
  });

  testWidgets('режисер стоїть першим у групі й веде до своїх робіт', (
    tester,
  ) async {
    await pumpApp(tester, tmdb: fakeTmdb());
    Future<void> wait() async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    await wait();
    expect(find.text('Знімальна група'), findsOneWidget);
    expect(find.text('Режисер, сценарист'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Дені Вільнев')).dx,
      lessThan(tester.getCenter(find.text('Ганс Ціммер')).dx),
    );
    await tester.tap(find.text('Дені Вільнев'));
    await tester.pumpAndSettle();
    await wait();
    final page = find.byType(PersonPage);
    expect(
      find.descendant(of: page, matching: find.text('Прибуття')),
      // Назва буває й на місці ще не завантаженого постера.
      findsWidgets,
    );
    // Це його роль, а не робота в групі.
    expect(
      find.descendant(of: page, matching: find.text('Вонка')),
      findsNothing,
    );
  });

  testWidgets('після збою TMDB блоки з’являються самі', (tester) async {
    var fail = true;
    final (dio, _) = fakeDio((request) {
      if (fail) return reply('', status: 500);
      return reply(
        request.uri.path.endsWith('multi')
            ? '{"results": [{"id": 1, "media_type": "movie", "title": "Дюна", '
                  '"original_title": "Dune", "release_date": "2021-01-01"}]}'
            : '{"overview": "Опис", "genres": [], "credits": {"cast": '
                  '[{"id": 7, "name": "Зендея"}], "crew": []}}',
      );
    });
    await pumpApp(tester, tmdb: Tmdb(dio, 'k'));
    await tester.tap(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Актори'), findsNothing);
    fail = false;
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(find.text('Зендея'), findsOneWidget);
  });

  for (final tv in [false, true]) {
    testWidgets('довгий опис розгортається, ${tv ? 'пультом' : 'дотиком'}', (
      tester,
    ) async {
      await pumpApp(
        tester,
        size: tv ? const Size(960, 540) : const Size(400, 900),
        tv: tv,
        tmdb: fakeTmdb(overview: 'Подорож Пола Атріда. ' * 60),
      );
      Future<void> wait() async {
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }

      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await wait();
      if (tv) {
        await press(LogicalKeyboardKey.arrowDown);
        await press(LogicalKeyboardKey.select);
      } else {
        await tester.ensureVisible(find.byType(PosterTile).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(PosterTile).first);
        await tester.pumpAndSettle();
      }
      await wait();
      expect(find.widgetWithText(ActionChip, 'Фантастика'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Пригоди'), findsOneWidget);
      expect(find.text('Опис із TMDB'), findsOneWidget);
      if (tv) {
        // Тестовий шрифт широкий, і кнопки займають два рядки.
        await press(LogicalKeyboardKey.arrowDown);
        await press(LogicalKeyboardKey.arrowDown);
        await press(LogicalKeyboardKey.select);
      } else {
        await tester.ensureVisible(find.text('Показати повністю'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Показати повністю'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Показати повністю'), findsNothing);
      if (tv) {
        // Кнопка з фокусом лишається на екрані.
        expect(find.text('Згорнути').hitTestable(), findsOneWidget);
        await press(LogicalKeyboardKey.select);
        expect(find.text('Показати повністю').hitTestable(), findsOneWidget);
      }
      // Рекомендації на екрані ще перевіряються.
      await wait();
    });
  }

  testWidgets('налаштування згадують TMDB і ведуть на його сайт', (
    tester,
  ) async {
    final opened = <Uri>[];
    await pumpApp(
      tester,
      tmdb: fakeTmdb(),
      opener: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    await tester.pump(const Duration(seconds: 5));
    await openTab(tester, 'Налаштування');
    expect(find.textContaining('not endorsed or certified'), findsOneWidget);
    expect(find.bySemanticsLabel('TMDB'), findsOneWidget);
    await tester.tap(find.text('themoviedb.org'));
    expect(opened.single.host, 'www.themoviedb.org');
  });

  testWidgets('без ключа TMDB блоку акторів немає', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    expect(find.text('Актори'), findsNothing);
  });

  testWidgets('сезони серіалу перемикаються на його сторінці', (tester) async {
    await pumpApp(tester, sources: [_Series()]);
    expect(find.byType(PosterTile), findsOneWidget);
    await tester.tap(find.byType(PosterTile));
    await tester.pumpAndSettle();
    expect(find.text('Роздачі сезону 1: 1'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Сезон 2'));
    await tester.pumpAndSettle();
    expect(find.text('Роздачі сезону 2: 2'), findsOneWidget);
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

    testWidgets('пульт проходить усі ряди головної по черзі', (tester) async {
      await pumpApp(
        tester,
        size: size,
        tv: true,
        tmdb: fakeTmdb(trending: true, genres: true),
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final rails = <String>[];
      for (var i = 0; i < 10; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
        // Перший стовпець: серед демонстраційних серіалів лише один.
        if (i == 0) await press(tester, LogicalKeyboardKey.arrowLeft);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        final focused = FocusManager.instance.primaryFocus!.context!;
        rails.add(focused.findAncestorWidgetOfExactType<TileRail>()!.title);
      }
      expect(rails, [
        'У тренді: фільми',
        'У тренді: серіали',
        'Останні релізи: фільми',
        'Останні релізи: серіали',
        for (final genre in HomeGenre.values) genre.title,
        'Кінонагороди',
      ]);
    });

    testWidgets('інша якість вибирається пультом', (tester) async {
      await pumpApp(tester, size: size, tv: true);
      final film = groupReleases([
        for (final release in demoReleases)
          if (release.title.contains('Dune (2021)')) release,
      ]).single;
      Navigator.of(tester.element(find.byType(TvShell))).push(
        MaterialPageRoute<void>(
          builder: (_) => TitlePage(group: film, heroTag: 'film'),
        ),
      );
      await tester.pumpAndSettle();
      // Тестовий шрифт широкий, тож кнопка в наступному рядку.
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      // Фокус спершу на роздачі головної кнопки, далі — нижча якість.
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      final player = tester.widget<PlayerPage>(find.byType(PlayerPage));
      expect(player.release.quality, Quality.fullHd1080);
    });

    testWidgets('від фільму через актора до іншого фільму пультом', (
      tester,
    ) async {
      await pumpApp(tester, size: size, tv: true, tmdb: fakeTmdb());
      Future<void> wait() async {
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }

      // Банер з’являється після відповіді TMDB і забирає фокус.
      await wait();
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      await wait();
      // Дорогою до акторів — рядки ключових слів.
      for (var i = 0; i < 6; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
        final focused = FocusManager.instance.primaryFocus!.context!;
        if (focused.findAncestorWidgetOfExactType<FocusableTile>() != null) {
          break;
        }
      }
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(PersonPage), findsOneWidget);
      // Фокус одразу на першому фільмі, він доступний.
      await wait();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      await wait();
      expect(find.byType(MissingNotice), findsOneWidget);
      // Фокус одразу на «Повідомити».
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Чекаю на цей фільм'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PersonPage), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(TitlePage), findsOneWidget);
      await wait();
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

class _Series extends DemoSource {
  static final _releases = [
    for (final (id, title) in [
      ('1', 'Тіні / Shadows (Сезон 1) (2019) 1080p'),
      ('2', 'Тіні / Shadows (Сезон 2) (2021) 1080p'),
      ('3', 'Shadows S02E01 2021 720p'),
    ])
      describeRelease(
        id: id,
        source: DemoSource.sourceId,
        title: title,
        sourceUrl: Uri.https('a.test'),
      ),
  ];

  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async =>
      SourcePage(_releases);
}

/// Новинки знають лише одну роздачу фільму, пошук — усі.
class _OnlyFirst extends DemoSource {
  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async =>
      SourcePage([demoReleases.first]);
}

/// Той самий фільм: другої назви немає в роздачі першого сайту.
class _TwoNames extends DemoSource {
  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async =>
      SourcePage([
        for (final title in ['Дюна (2021) 2160p Ukr', 'Арракіс (2021) 1080p'])
          describeRelease(
            id: title,
            source: DemoSource.sourceId,
            title: title,
            sourceUrl: Uri.https('a.test'),
          ),
      ]);
}
