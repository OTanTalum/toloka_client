import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/storage/library_store.dart';

import 'pump_app.dart';

class _Player extends FakePlayer {
  _Player({this.fails = false});

  final bool fails;
  int cleared = 0;

  @override
  Future<void> clearCache() async {
    cleared++;
    if (fails) throw PlatformException(code: 'failed');
  }
}

void main() {
  Future<TitleGroup> dune() async {
    final page = await const DemoSource().search(
      SearchQuery(title: 'дюна'),
      cancel: CancelSignal(),
    );
    return groupReleases(page.releases).first;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('кеш видаляється після підтвердження, обране лишається', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final store = LibraryStore(db);
    final group = await dune();
    final player = _Player();
    var images = 0;
    await pumpApp(
      tester,
      database: db,
      player: player,
      clearImages: () async => images++,
    );
    await store.addFavorite(group);
    await store.saveArtwork(group, (poster: null, wide: null), tmdb: false);
    expect(await store.cachedList('latest'), isNotNull);

    await openTab(tester, 'Налаштування');
    await tap(tester, 'Очистити кеш');
    await tap(tester, 'Скасувати');
    expect((player.cleared, images), (0, 0));

    await tap(tester, 'Очистити кеш');
    await tap(tester, 'Очистити');
    expect((player.cleared, images), (1, 1));
    expect(await store.cachedList('latest'), isNull);
    expect(await store.artwork(group, tmdb: false), isNull);
    expect(await store.favorites(), hasLength(1));
    expect(find.text('Кеш очищено'), findsOneWidget);
  });

  testWidgets('вибраний ліміт для відео зберігається', (tester) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    await pumpApp(tester, database: db);
    await openTab(tester, 'Налаштування');
    expect(find.text('До 2 ГБ'), findsOneWidget);
    await tap(tester, 'Місце для відео');
    await tap(tester, 'До 5 ГБ');
    expect(find.text('До 5 ГБ'), findsOneWidget);
    expect(await LibraryStore(db).videoLimit(), 5 * 1024 * 1024 * 1024);
  });

  testWidgets('збій рушія видно, але решта кешу видаляється', (tester) async {
    var images = 0;
    await pumpApp(
      tester,
      player: _Player(fails: true),
      clearImages: () async => images++,
    );
    await openTab(tester, 'Налаштування');
    await tap(tester, 'Очистити кеш');
    await tap(tester, 'Очистити');
    expect(images, 1);
    expect(find.text('Не вдалося очистити весь кеш'), findsOneWidget);
  });
}
