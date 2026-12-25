import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/ui/common/catalog_tile.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

class _Counting extends DemoSource {
  final queries = <String>[];

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) {
    queries.add(query.title);
    return super.search(query, cursor: cursor, cancel: cancel);
  }
}

void main() {
  testWidgets('рекомендації перевіряються, лише коли їх видно', (tester) async {
    Future<void> wait() async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    final site = _Counting();
    // Блок одразу за нижнім краєм: список його вже підготував.
    await pumpApp(
      tester,
      size: const Size(400, 1400),
      sources: [site],
      tmdb: fakeTmdb(),
    );
    await wait();
    await tester.ensureVisible(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PosterTile).first);
    await wait();
    final title = find.text('Рекомендації', skipOffstage: false);
    expect(title, findsOneWidget);
    expect(site.queries, isNot(contains('Arrival')));

    await tester.ensureVisible(title);
    await wait();
    await wait();
    expect(site.queries, contains('Arrival'));
    expect(find.byIcon(Icons.lock), findsWidgets);
    expect(find.byType(CatalogTile), findsWidgets);
    expect(find.byType(TitlePage), findsOneWidget);
  });
}
