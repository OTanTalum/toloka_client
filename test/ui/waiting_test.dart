import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

/// Трекер, на якому «Вонка» з'являється згодом.
class LateSite extends DemoSource {
  bool wonka = false;
  bool inLatest = false;
  final queries = <String>[];

  final _wonka = describeRelease(
    id: 'wonka',
    source: DemoSource.sourceId,
    title: 'Вонка / Wonka (2023) 1080p Ukr',
    sourceUrl: Uri.https('example.com', '/wonka'),
  );

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    queries.add(query.title);
    return SourcePage([
      ...(await super.search(query, cancel: cancel)).releases,
      if (wonka && query.title == 'Wonka') _wonka,
    ]);
  }

  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async => SourcePage(
    [...(await super.latest(cancel: cancel)).releases, if (inLatest) _wonka],
  );
}

Future<void> wait(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

/// Додає «Вонку» до очікуваних зі сторінки фільму.
Future<void> follow(WidgetTester tester) async {
  await search(tester, 'вонка');
  await wait(tester);
  expect(find.textContaining('Поки не подивитися'), findsOneWidget);
  expect(find.text('Немає'), findsOneWidget);
  await tester.tap(find.text('Вонка').last);
  await wait(tester);
  expect(find.byType(CatalogTitlePage), findsOneWidget);
  expect(find.text('Подивитися поки не можна'), findsOneWidget);
  expect(find.byType(ReleaseRow), findsNothing);
  await tester.tap(find.textContaining('Повідомити'));
  await tester.pumpAndSettle();
  expect(find.text('Чекаю на цей фільм'), findsOneWidget);
}

void main() {
  testWidgets('очікуваний фільм помічено серед новинок', (tester) async {
    final site = LateSite();
    final db = memoryDatabase();
    addTearDown(db.close);
    final tmdb = fakeTmdb(search: ['Вонка']);
    await pumpApp(tester, tmdb: tmdb, sources: [site], database: db);
    await follow(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await openTab(tester, 'Моє');
    expect(find.text('Чекаю'), findsOneWidget);

    site.inLatest = true;
    site.queries.clear();
    await openTab(tester, 'Головна');
    await tester.fling(
      find.byType(CustomScrollView).first,
      const Offset(0, 600),
      1500,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('На трекерах з’явилося: Вонка'), findsOneWidget);
    // Про фільм окремо не питали.
    expect(site.queries, isNot(contains('Wonka')));

    await tester.tap(find.text('Моє'));
    await tester.pumpAndSettle();
    expect(find.text('З’явилося на трекерах'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Відкрити'));
    await wait(tester);
    expect(find.byType(ReleaseRow), findsWidgets);
    expect(await LibraryStore(db).waiting(), isEmpty);
  });

  testWidgets('трекери питаються раз на добу, список переживає запуск', (
    tester,
  ) async {
    final site = LateSite();
    final db = memoryDatabase();
    addTearDown(db.close);
    await pumpApp(
      tester,
      tmdb: fakeTmdb(search: ['Вонка']),
      sources: [site],
      database: db,
    );
    await follow(tester);
    final store = LibraryStore(db);
    final saved = (await store.waiting()).single;
    expect(saved.title.title, 'Вонка');
    expect(saved.title.artwork.poster?.path, '/t/p/w500/2.jpg');

    site
      ..wonka = true
      ..queries.clear();
    Future<void> restart() async {
      await pumpApp(
        tester,
        tmdb: fakeTmdb(search: ['Вонка']),
        sources: [site],
        database: db,
      );
      await tester.pump(const Duration(seconds: 61));
      await wait(tester);
    }

    await restart();
    expect(site.queries, isEmpty);

    await store.saveWaiting([
      WaitingEntry(
        title: saved.title,
        checkedAt: DateTime.now().subtract(const Duration(days: 2)),
      ),
    ]);
    await restart();
    expect(site.queries, ['Wonka']);
    expect((await store.waiting()).single.releases, hasLength(1));
    // Позначка в меню.
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('1')),
      findsOneWidget,
    );
  });
}
