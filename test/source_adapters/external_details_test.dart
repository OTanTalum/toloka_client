import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/source_adapters/uakino_source.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/ui/common/catalog_tile.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import '../ui/pump_app.dart';

class _UAKino extends UaKinoSource {
  _UAKino() : super(Dio());

  bool available = false;
  int calls = 0;

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    calls++;
    return SourcePage([
      if (available)
        describeRelease(
          id: '42',
          source: id,
          title: 'Вонка / Wonka (2023) 1080p Ukr',
          sourceUrl: Uri.https('example.org', '/movie'),
        ),
    ]);
  }
}

void main() {
  testWidgets('після повернення з деталей замість замка видно якість', (tester) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final title = parseTmdbSearch(jsonEncode({
      'results': [
        {
          'id': 42,
          'media_type': 'movie',
          'title': 'Wonka',
          'original_title': 'Wonka',
          'release_date': '2023-12-01',
        },
      ],
    })).single;
    final store = LibraryStore(db);
    await store.saveAvailability(title, const []);
    final extra = _UAKino()..available = true;
    await pumpApp(tester, sources: [const DemoSource(), extra], database: db);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: SizedBox(
          width: 160,
          child: CatalogTile(title: title, heroPrefix: 'test'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final tile = find.byType(CatalogTile);
    expect(find.descendant(of: tile, matching: find.byType(LockedImage)), findsOneWidget);
    expect(extra.calls, 0);
    await tester.tap(find.descendant(of: tile, matching: find.byType(LockedImage)));
    await tester.pumpAndSettle();
    expect(find.byType(ReleaseRow), findsOneWidget);
    expect((await store.availability(title))?.single.source, 'uakino');
    nav.pop();
    await tester.pumpAndSettle();
    expect(find.descendant(of: tile, matching: find.byType(LockedImage)), findsNothing);
    expect(find.descendant(of: tile, matching: find.text('1080p')), findsOneWidget);
  });

  testWidgets('перевірка з картки повторює запит до UAKino', (tester) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final title = parseTmdbSearch(jsonEncode({
      'results': [
        {
          'id': 42,
          'media_type': 'movie',
          'title': 'Wonka',
          'original_title': 'Wonka',
          'release_date': '2023-12-01',
        },
      ],
    })).single;
    await LibraryStore(db).saveAvailability(title, const []);
    final extra = _UAKino();
    await pumpApp(tester, sources: [const DemoSource(), extra], database: db);
    expect(extra.calls, 0);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(
      builder: (_) => CatalogTitlePage(title: title, heroTag: 'movie'),
    ));
    await tester.pumpAndSettle();
    expect(extra.calls, 1);
    expect(find.byType(ReleaseRow), findsNothing);
    extra.available = true;
    await tester.tap(find.text('Перевірити ще раз'));
    await tester.pump();
    // Окремі кадри для очистки кешу, очікування плитки і відповіді сайту.
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpAndSettle();
    expect(extra.calls, greaterThan(1));
    final page = tester.widget<TitlePage>(find.byType(TitlePage));
    expect(page.group.releases.map((r) => r.source), contains('uakino'),
        reason: tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(' / '));
    expect(find.byType(ReleaseRow), findsOneWidget);
    expect(find.textContaining('UAKino'), findsWidgets);
  });
}
