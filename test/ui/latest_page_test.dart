import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/ui/common/catalog_tile.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/home/latest_page.dart';
import 'package:toloka_client/ui/search/catalog_page.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

/// По [perPage] фільмів на сторінці, 4K лише на першій. [broken] — сторінки,
/// які дають збій.
class _Paged extends DemoSource implements PagedLatestSource {
  _Paged({this.pages = 3, this.repeat = false});

  static const perPage = 30;
  final int pages;

  /// Сайт не зважає на курсор.
  final bool repeat;
  final broken = <int>{};
  final asked = <String>[];

  SourcePage _page(int page) => SourcePage(
    [
      for (var i = 0; i < perPage; i++)
        describeRelease(
          id: '$page-$i',
          source: DemoSource.sourceId,
          title:
              'Фільм ${page * 100 + i} (2024) ${page == 1 ? 2160 : 1080}p Ukr',
          addedOn: DateTime.utc(2026, 12, 30 - page, 0, 60 - i),
          sourceUrl: Uri.https('a.test'),
        ),
    ],
    nextCursor: repeat
        ? '2'
        : page < pages
        ? '${page + 1}'
        : null,
  );

  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async => _page(1);

  @override
  Future<SourcePage> latestAfter(
    String cursor, {
    required CancelSignal cancel,
  }) async {
    asked.add(cursor);
    final page = int.parse(cursor);
    if (broken.contains(page)) throw const SourceException(SourceStatus.failed);
    return _page(page);
  }
}

Finder more(String title) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(TileRail)),
  matching: find.widgetWithText(TextButton, 'Більше'),
);

void main() {
  const films = 'Останні релізи: фільми';
  final onPage = find.byType(LatestPage);
  Finder film(int number) =>
      find.descendant(of: onPage, matching: find.text('Фільм $number'));

  Future<void> open(WidgetTester tester, String title) async {
    await tester.scrollUntilVisible(
      find.text(title),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(more(title));
    await tester.pumpAndSettle();
  }

  Future<void> toEnd(WidgetTester tester) async {
    await tester.drag(
      find.descendant(of: onPage, matching: find.byType(CustomScrollView)),
      const Offset(0, -20000),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('розділ показує все й довантажує старіше до кінця', (
    tester,
  ) async {
    final source = _Paged();
    await pumpApp(tester, size: const Size(360, 740), sources: [source]);
    await open(tester, films);
    expect(film(100), findsWidgets);
    expect(source.asked, isEmpty);
    await toEnd(tester);
    expect(source.asked, ['2']);
    await toEnd(tester);
    await toEnd(tester);
    expect(source.asked, ['2', '3']);
    expect(film(329), findsWidgets);
    expect(
      find.descendant(
        of: onPage,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
  });

  testWidgets('після збою ту саму сторінку можна спитати ще раз', (
    tester,
  ) async {
    final source = _Paged(pages: 2)..broken.add(2);
    await pumpApp(tester, size: const Size(360, 740), sources: [source]);
    await open(tester, films);
    await toEnd(tester);
    expect(find.text('Спробувати ще'), findsOneWidget);
    source.broken.clear();
    await tester.tap(find.text('Спробувати ще'));
    await tester.pumpAndSettle();
    await toEnd(tester);
    expect(source.asked, ['2', '2']);
    expect(film(229), findsWidgets);
  });

  testWidgets('порожні для розділу сторінки не вантажаться без кінця', (
    tester,
  ) async {
    final source = _Paged(pages: 50);
    await pumpApp(tester, size: const Size(360, 740), sources: [source]);
    await open(tester, 'Нове в 4K');
    await toEnd(tester);
    await toEnd(tester);
    expect(source.asked, ['2', '3', '4']);
    await tester.tap(find.text('Шукати далі'));
    await tester.pumpAndSettle();
    expect(source.asked, ['2', '3', '4', '5', '6', '7']);
  });

  testWidgets('сайт, який повторює сторінку, більше не питається', (
    tester,
  ) async {
    final source = _Paged(repeat: true);
    await pumpApp(tester, size: const Size(360, 740), sources: [source]);
    await open(tester, films);
    for (var i = 0; i < 4; i++) {
      await toEnd(tester);
    }
    expect(source.asked, ['2']);
  });

  testWidgets('без старіших роздач короткий ряд не має «Більше»', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text(films), findsOneWidget);
    expect(find.text('Більше'), findsNothing);
  });

  testWidgets('тренди відкриваються й гортаються сторінками TMDB', (
    tester,
  ) async {
    await pumpApp(tester, tmdb: fakeTmdb(trending: true));
    Future<void> wait() async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    await wait();
    await tester.tap(more('У тренді: фільми'));
    // Індикатор унизу крутиться, доки вантажиться друга сторінка.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await wait();
    final page = find.byType(CatalogPage);
    Set<String> titles() => tester
        .widgetList<CatalogTile>(
          find.descendant(of: page, matching: find.byType(CatalogTile)),
        )
        .map((t) => t.title.title)
        .toSet();
    expect(titles(), {'Дюна', 'Вонка', 'Дюна: Частина друга'});
    await tester.tap(
      find.descendant(
        of: page,
        matching: find.widgetWithText(ChoiceChip, 'Серіали'),
      ),
    );
    await wait();
    expect(titles(), {'Чорнобиль', 'Тіні', 'Хвиля'});
  });

  testWidgets('пультом розділ відкриває остання плитка ряду', (tester) async {
    await pumpApp(
      tester,
      size: const Size(960, 540),
      tv: true,
      sources: [_Paged()],
    );
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    expect(find.widgetWithText(TextButton, 'Більше'), findsNothing);
    await press(LogicalKeyboardKey.arrowDown);
    String label() => FocusManager.instance.primaryFocus!.context!
        .findAncestorWidgetOfExactType<FocusableTile>()!
        .label;
    for (var i = 0; i < 20 && !label().startsWith('Більше'); i++) {
      await press(LogicalKeyboardKey.arrowRight);
    }
    await press(LogicalKeyboardKey.select);
    expect(onPage, findsOneWidget);
    // Фокус одразу на першому фільмі, а вниз довантажується старіше.
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      focused.findAncestorWidgetOfExactType<PosterTile>()!.group.name,
      'Фільм 100',
    );
    for (var i = 0; i < 9; i++) {
      await press(LogicalKeyboardKey.arrowDown);
    }
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<PosterTile>()!
          .group
          .name,
      startsWith('Фільм 2'),
    );
  });
}
