import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/ui/common/catalog_tile.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/home/history_picks.dart';
import 'package:toloka_client/ui/home/history_picks_page.dart';
import 'package:toloka_client/ui/library/library_state.dart';
import 'package:toloka_client/ui/providers.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

WatchEntry _watched(String title, {int minute = 50}) {
  final release = describeRelease(
    id: title,
    source: 'demo',
    title: '$title 1080p',
    sourceUrl: Uri.https('example.com', '/'),
  );
  return WatchEntry(
    group: groupReleases([release]).single,
    release: release,
    fileName: 'film.mkv',
    position: Duration(minutes: minute),
    duration: const Duration(minutes: 100),
    watchedAt: DateTime(2026, 12, 20),
  );
}

TmdbTitle _title(int id) => (
  id: id,
  kind: TitleKind.film,
  title: '$id',
  original: '$id',
  names: {'$id'},
  year: 2020,
  released: null,
  artwork: (poster: null, wide: null),
  genres: const {},
  rating: null,
);

const _rail = HistoryPicksPage.title;
final duneEntry = _watched('Дюна / Dune (2021)');

void main() {
  test('вище стоїть те, що радять до кількох фільмів', () {
    final ranked = rankPicks([
      [_title(1), _title(2), _title(3)],
      [_title(4), _title(3)],
    ]);
    expect([for (final t in ranked) t.id], [3, 1, 2, 4]);
    expect(rankPicks([[], []]), isEmpty);
  });

  group('за історією', () {
    late LibraryStore store;
    late ProviderContainer container;
    final seen = <Uri>[];

    setUp(() {
      seen.clear();
      final db = memoryDatabase();
      addTearDown(db.close);
      store = LibraryStore(db);
      container = ProviderContainer(
        overrides: [
          libraryStoreProvider.overrideWithValue(store),
          tmdbProvider.overrideWithValue(fakeTmdb(seen: seen)),
        ],
      );
      addTearDown(container.dispose);
    });

    Future<List<String>> picks() async {
      await container.read(libraryProvider.future);
      container.listen(historyPicksProvider, (_, _) {});
      final found = await container.read(historyPicksProvider.future);
      return [for (final t in found.titles) t.title];
    }

    List<String> now() => [
      for (final t in container.read(historyPicksProvider).value!.titles)
        t.title,
    ];

    test('наступна сторінка стає нижче, далі питати нічого', () async {
      await store.saveEntry(duneEntry);
      expect(await picks(), ['Дюна: Частина друга', 'Вонка']);
      await container.read(historyPicksProvider.notifier).loadMore();
      expect(now(), ['Дюна: Частина друга', 'Вонка', 'Прибуття']);
      expect(container.read(historyPicksProvider).value!.hasMore, isFalse);
    });

    test('переглянуте не радиться, навіть увімкнене на мить', () async {
      await store.saveEntry(duneEntry);
      await store.saveEntry(_watched('Вонка / Wonka (2023)', minute: 1));
      expect(await picks(), ['Дюна: Частина друга']);
      expect(container.read(historyPicksProvider).value!.watched, hasLength(1));
    });

    test('збереження місця під час перегляду нічого не перепитує', () async {
      await store.saveEntry(duneEntry);
      await picks();
      await container.read(historyPicksProvider.notifier).loadMore();
      final asked = seen.length;
      await container
          .read(libraryProvider.notifier)
          .saveEntry(_watched('Дюна / Dune (2021)', minute: 60));
      await container.pump();
      expect(now(), hasLength(3));
      expect(seen, hasLength(asked));
    });

    test('без історії запитів немає', () async {
      expect(await picks(), isEmpty);
      expect(seen, isEmpty);
    });
  });

  for (final tv in [false, true]) {
    testWidgets('ряд веде до повного списку, ${tv ? 'телевізор' : 'телефон'}', (
      tester,
    ) async {
      Future<void> settle() async {
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
        }
      }

      final db = memoryDatabase();
      addTearDown(db.close);
      await LibraryStore(db).saveEntry(duneEntry);
      await pumpApp(
        tester,
        size: tv ? const Size(960, 540) : const Size(400, 1400),
        tv: tv,
        database: db,
        tmdb: fakeTmdb(),
      );
      await settle();
      final rail = find.ancestor(
        of: find.text(_rail, skipOffstage: false),
        matching: find.byType(TileRail, skipOffstage: false),
      );
      await tester.ensureVisible(rail);
      await settle();
      expect(
        find.descendant(of: rail, matching: find.byType(CatalogTile)),
        findsNWidgets(2),
      );

      await tester.tap(
        find.descendant(of: rail, matching: find.text('Більше')).first,
      );
      await settle();
      expect(find.byType(HistoryPicksPage), findsOneWidget);
      expect(find.text('Бо ви дивилися: Дюна'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Прибуття').first,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await settle();
      expect(find.text('Прибуття'), findsWidgets);
    });
  }

  testWidgets('без історії ряду немає', (tester) async {
    await pumpApp(tester, tmdb: fakeTmdb());
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(_rail), findsNothing);
  });
}
