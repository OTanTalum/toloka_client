import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/sources/title_metadata.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/title/detail_status.dart';

void main() {
  testWidgets('окремі оцінки та статуси джерел на сторінці', (tester) async {
    final DetailKey lookup = (catalog: null, seed: TitleGroup.unreleased(
      names: ['Sintel'], year: 2010, kind: TitleKind.film,
    ));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        titleMetadataProvider(lookup).overrideWith((ref) async =>
          const TitleMetadata(imdb: 'tt1234567', tmdb: (value: 7.3, votes: 128))),
        imdbScoreProvider(('tt1234567', false)).overrideWith((ref) async =>
          (value: 8.1, votes: 520)),
        detailScanProvider(lookup).overrideWith((ref) => Stream.value((
          group: null,
          reports: const [
            SourceReport(sourceId: 'exampleA', sourceName: 'ExampleA', status: SourceStatus.blocked),
            SourceReport(sourceId: 'exampleB', sourceName: 'ExampleB', status: SourceStatus.empty),
          ],
        ))),
      ],
      child: MaterialApp(home: Scaffold(body: Column(children: [
        RatingLine(lookup: lookup, series: false),
        SourceProgress(lookup: lookup),
      ]))),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('8.1/10'), findsOneWidget);
    expect(find.textContaining('7.3/10'), findsOneWidget);
    await tester.tap(find.textContaining('Перевірено джерел'));
    await tester.pumpAndSettle();
    expect(find.text('ExampleA'), findsOneWidget);
    expect(find.textContaining('403'), findsOneWidget);
    expect(find.text('нічого не знайдено'), findsOneWidget);
  });
}
