import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/ui/common/catalog_tile.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/search/search_state.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import '../sources/fake_http.dart';
import 'fake_tmdb.dart';
import 'pump_app.dart';

/// Відповідає, лише коли [ready] завершено.
class SlowSite extends DemoSource {
  final ready = Completer<void>();
  final queries = <String>[];

  @override
  Duration get timeout => const Duration(minutes: 1);

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    queries.add(query.title);
    await ready.future;
    return super.search(query, cancel: cancel);
  }
}

/// Індикатори крутяться, доки відповіді не прийдуть, тож просто минає час.
Future<void> wait(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  await tester.pumpAndSettle();
}

Future<void> toggleGenre(WidgetTester tester, String name) async {
  await tester.tap(find.text('Фільтри'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilterChip, name));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tapAt(const Offset(10, 10));
  await wait(tester);
}

void main() {
  testWidgets('без назви фільтри шукають у каталозі', (tester) async {
    final seen = <Uri>[];
    await pumpApp(tester, tmdb: fakeTmdb(seen: seen));
    await openTab(tester, 'Пошук');
    expect(find.textContaining('виберіть жанр'), findsOneWidget);
    await toggleGenre(tester, 'Фантастика');
    expect(find.byType(CatalogTile), findsNWidgets(3));
    expect(find.byIcon(Icons.lock), findsOneWidget);
    expect(find.text('За новизною'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Усе'), findsNothing);
    Uri last() => seen.lastWhere((uri) => uri.path.contains('/discover/'));
    expect(last().queryParameters['with_genres'], '878');

    await tester.tap(find.text('Фільтри'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Додати слово'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'косм');
    await tester.pumpAndSettle();
    await tester.tap(find.text('космос'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(const Offset(10, 10));
    await wait(tester);
    expect(last().queryParameters['with_keywords'], '9882');

    // Серед серіалів жахів немає.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Серіали'));
    await wait(tester);
    expect(last().queryParameters['with_genres'], '10765');
    await toggleGenre(tester, 'Жахи');
    expect(find.textContaining('не має такого жанру'), findsOneWidget);
  });

  testWidgets('англійське слово шукається в TMDB', (tester) async {
    final seen = <Uri>[];
    await pumpApp(tester, tmdb: fakeTmdb(seen: seen));
    await openTab(tester, 'Пошук');
    await tester.tap(find.text('Фільтри'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Додати слово'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'spac');
    await tester.enterText(find.byType(TextField).last, 'space');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(seen.where((uri) => uri.path == '/3/search/keyword'), hasLength(1));
    // Відоме слово перекладено.
    expect(find.text('космос'), findsOneWidget);
    expect(find.text('space colony'), findsOneWidget);
  });

  testWidgets('з назвою жанр і оцінка беруться з TMDB', (tester) async {
    final seen = <Uri>[];
    await pumpApp(tester, tmdb: fakeTmdb(seen: seen));
    await search(tester, 'дюна');
    // Спершу фільми з каталогу, далі те, чого він не знає.
    List<int?> years() => [
      for (final tile in tester.widgetList<CatalogTile>(
        find.byType(CatalogTile),
      ))
        tile.title.year,
      for (final tile in tester.widgetList<PosterTile>(find.byType(PosterTile)))
        tile.group.year,
    ];
    expect(years(), [2021, 2024, 1984]);
    expect(find.textContaining('Ще на трекерах'), findsOneWidget);

    await tester.tap(find.text('За збігом'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('За оцінкою TMDB'));
    await wait(tester);
    // Невідома оцінка фільму 1984 року — в кінці.
    expect(years(), [2024, 2021, 1984]);

    await toggleGenre(tester, 'Фантастика');
    expect(years(), [2024, 2021]);
    await toggleGenre(tester, 'Пригоди');
    expect(years(), [2024]);
    expect(
      seen.where(
        (uri) => uri.path.contains('/discover/') && !isGenreRail(uri),
      ),
      isEmpty,
    );
  });

  testWidgets('за IMDb порядок змінюється, коли відомі всі оцінки', (
    tester,
  ) async {
    final ready = Completer<void>();
    await pumpApp(
      tester,
      tmdb: fakeTmdb(search: ['Дюна', 'Дюна: Частина друга', 'Вонка']),
      // Фільм 2 не відповідає, номер 1 оцінки ще не має.
      overrides: [
        imdbRatingsProvider.overrideWithValue(
          fakeImdb({1: null, 3: 8.5}, broken: {2}, ready: ready.future),
        ),
      ],
    );
    await search(tester, 'дюна');
    await wait(tester);
    List<(String, String?)> shown() => [
      for (final tile in tester.widgetList<CatalogTile>(
        find.byType(CatalogTile),
      ))
        (tile.title.title, tile.note),
    ];
    await tester.tap(find.text('За збігом'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('За оцінкою IMDb'));
    await wait(tester);
    expect(find.textContaining('перевіряємо оцінки IMDb'), findsOneWidget);
    expect(shown().first.$1, 'Дюна');
    ready.complete();
    await wait(tester);
    expect(shown(), [
      ('Дюна: Частина друга', 'IMDb 8.5'),
      ('Дюна', null),
      ('Вонка', null),
    ]);
    expect(find.textContaining('IMDb через збій: 1'), findsOneWidget);
  });

  testWidgets('знайдене пошуком зберігається як наявне', (tester) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    await pumpApp(tester, tmdb: fakeTmdb(), database: db);
    await search(tester, 'дюна');
    await wait(tester);
    final rows = await db.select(db.cachedLists).get();
    expect(
      rows.where((r) => r.id.startsWith('available:') && r.data != '[]'),
      hasLength(2),
    );
  });

  testWidgets('каталог видно раніше за відповідь трекерів', (tester) async {
    final site = SlowSite();
    await pumpApp(tester, tmdb: fakeTmdb(), sources: [site]);
    await openTab(tester, 'Пошук');
    await tester.enterText(find.byType(TextField), 'дюна');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(CatalogTile), findsNWidgets(2));
    expect(find.text('Перевіряємо…'), findsNWidgets(2));
    expect(find.textContaining('шукаємо на трекерах'), findsOneWidget);

    site.ready.complete();
    await wait(tester);
    expect(find.text('Перевіряємо…'), findsNothing);
    expect(find.textContaining('Можна дивитися'), findsOneWidget);
    expect(find.textContaining('Поки не подивитися'), findsNothing);
    expect(find.text('4K'), findsNWidgets(2));
    // Плитки взяли роздачі зі спільного пошуку й нічого не питали самі.
    expect(site.queries, ['дюна']);
    await tester.tap(find.byType(CatalogTile).first);
    await wait(tester);
    expect(find.byType(TitlePage), findsOneWidget);
  });

  testWidgets('фільму без роздач — замок, фільтр якості його ховає', (
    tester,
  ) async {
    await pumpApp(tester, tmdb: fakeTmdb());
    await search(tester, 'sintel');
    await wait(tester);
    // Sintel каталог не знає, але знайдене на трекері лишається.
    expect(find.byType(PosterTile), findsOneWidget);
    expect(find.byType(CatalogTile), findsNWidgets(2));
    ProviderScope.containerOf(tester.element(find.byType(TextField)))
        .read(searchProvider.notifier)
        .toggleQuality(Quality.hd720);
    await wait(tester);
    expect(find.byType(CatalogTile), findsNothing);
    expect(find.byType(PosterTile), findsOneWidget);
  });

  testWidgets('після повернення з фільму список лишається на місці', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(400, 700), tmdb: fakeTmdb());
    await search(tester, 'дюна');
    await wait(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    double offset() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;
    final before = offset();
    expect(before, greaterThan(100));
    await tester.tap(find.byType(CatalogTile).first);
    await wait(tester);
    await tester.tap(find.byType(BackButton));
    await wait(tester);
    expect(offset(), before);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('без відповіді TMDB лишається знайдене на трекерах', (
    tester,
  ) async {
    final (dio, _) = fakeDio((_) => reply('', status: 500));
    await pumpApp(tester, tmdb: Tmdb(dio, 'key'));
    await search(tester, 'дюна');
    await wait(tester);
    expect(find.byType(PosterTile), findsNWidgets(3));
    expect(find.textContaining('TMDB не відповідає'), findsOneWidget);
  });

  testWidgets('без ключа TMDB жанрів у фільтрах немає', (tester) async {
    await pumpApp(tester);
    await openTab(tester, 'Пошук');
    await tester.tap(find.text('Фільтри'));
    await tester.pumpAndSettle();
    expect(find.text('Жанри'), findsNothing);
    expect(find.text('Якість'), findsOneWidget);
  });
}
