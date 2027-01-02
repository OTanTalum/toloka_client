import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/detail_search.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/ui/common/poster_image.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

void main() {
  testWidgets('сторінка не блимає, доки трекери відповідають', (tester) async {
    final TmdbTitle title = (
      id: 1,
      kind: TitleKind.film,
      title: 'Дюна',
      original: 'Dune',
      names: {'Дюна', 'Dune'},
      year: 2021,
      released: DateTime.utc(2021),
      artwork: (poster: Uri.https('a.test', '/p.jpg'), wide: null),
      genres: {878},
      rating: 7.8,
    );
    final releases = [
      for (final id in ['dune-1080', 'dune-720', 'dune-4k'])
        demoReleases.firstWhere((r) => r.id == id),
    ];
    final scan = StreamController<DetailResult>();
    addTearDown(scan.close);
    final seen = <Uri>[];
    await pumpApp(
      tester,
      // Усі блоки сторінки мають бути на екрані одразу.
      size: const Size(1280, 4000),
      tmdb: fakeTmdb(seen: seen),
      sources: [const FakeScreenshots()],
      overrides: [
        detailScanProvider(
          catalogKey(CatalogRequest(title)),
        ).overrideWith((_) => scan.stream),
      ],
    );
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push<void>(
            MaterialPageRoute(
              builder: (_) => CatalogTitlePage(title: title, heroTag: 'x'),
            ),
          ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    await settle();
    final page = find.byType(CatalogTitlePage);
    Finder on(Finder finder) => find.descendant(of: page, matching: finder);
    final steady = [
      on(find.text('Дюна')),
      on(find.textContaining('Пол Атрід')),
      on(find.widgetWithText(ActionChip, 'Фантастика')),
      on(find.text('Ключові слова')),
      on(find.text('Актори')),
      on(find.text('Знімальна група')),
    ];
    for (final finder in steady) {
      expect(finder, findsWidgets);
    }
    final poster = tester.state(
      on(find.descendant(of: find.byType(Hero), matching: find.byType(Image))).first,
    );
    final backdrop = on(
      find.descendant(
        of: find.byType(PosterBackdrop),
        matching: find.byType(Image),
      ),
    );
    expect(backdrop, findsOneWidget);
    final asked = seen.length;
    final card = TitleGroup.unreleased(
      names: ['Дюна', 'Dune'],
      year: 2021,
      kind: TitleKind.film,
    );
    for (var count = 1; count <= releases.length; count++) {
      scan.add((
        group: TitleGroup.details(card, releases.take(count)),
        reports: const [
          SourceReport(
            sourceId: DemoSource.sourceId,
            sourceName: 'Демо',
            status: SourceStatus.pending,
          ),
        ],
      ));
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        for (final finder in [...steady, backdrop]) {
          expect(finder, findsWidgets, reason: 'роздач: $count, кадр $frame');
        }
        if (count > 1) {
          expect(on(find.bySemanticsLabel('Скріншот 1 з 3')), findsOneWidget);
        }
      }
      expect(on(find.byType(ReleaseRow)), findsNWidgets(count));
      expect(
        tester.state(
          on(find.descendant(of: find.byType(Hero), matching: find.byType(Image))).first,
        ),
        same(poster),
      );
    }
    await settle();
    final again = seen
        .skip(asked)
        .where((uri) => uri.path == '/3/movie/1')
        .toList();
    expect(again, isEmpty);
  });
}
