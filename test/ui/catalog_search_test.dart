import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/ui/catalog_tile.dart';
import 'package:toloka_client/ui/tiles.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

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
    List<int?> years() => [
      for (final tile in tester.widgetList<PosterTile>(find.byType(PosterTile)))
        tile.group.year,
    ];
    expect(years(), hasLength(3));

    await tester.tap(find.text('За якістю'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('За оцінкою'));
    await wait(tester);
    // Невідома оцінка фільму 1984 року — в кінці.
    expect(years(), [2024, 2021, 1984]);

    await toggleGenre(tester, 'Фантастика');
    expect(years(), [2024, 2021]);
    expect(find.textContaining('TMDB не впізнав: 1'), findsOneWidget);
    await toggleGenre(tester, 'Пригоди');
    expect(years(), [2024]);
    expect(seen.where((uri) => uri.path.contains('/discover/')), isEmpty);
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
