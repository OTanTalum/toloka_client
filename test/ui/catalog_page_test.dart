import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/ui/common/catalog_tile.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/search/catalog_page.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

/// Паузи між запитами минають лише разом із часом тесту.
Future<void> wait(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('жанр веде до добірки, фільм без торенту під замком', (
    tester,
  ) async {
    final seen = <Uri>[];
    await pumpApp(
      tester,
      tmdb: fakeTmdb(seen: seen),
      overrides: [
        imdbRatingsProvider.overrideWithValue(fakeImdb({1: 8.5, 2: 9})),
      ],
    );
    await tester.tap(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    await wait(tester);
    await tester.tap(find.widgetWithText(ActionChip, 'Фантастика'));
    // Індикатор наступної сторінки крутиться, доки вона не прийде.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpAndSettle();
    expect(find.byType(CatalogPage), findsOneWidget);
    final first = seen.firstWhere((uri) => uri.path == '/3/discover/movie');
    expect(first.queryParameters['with_genres'], '878');
    // Друга сторінка довантажилася сама.
    expect(find.byType(CatalogTile), findsNWidgets(3));
    expect(find.byIcon(Icons.lock), findsOneWidget);

    await tester.tap(find.text('Вонка').last);
    await tester.pumpAndSettle();
    await wait(tester);
    await tester.tap(find.text('Перевірити ще раз'));
    await tester.pump();
    expect(find.text('Перевіряємо трекери…'), findsOneWidget);
    await wait(tester);
    expect(find.text('Подивитися поки не можна'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await wait(tester);
    expect(find.byIcon(Icons.lock), findsOneWidget);

    await tester.tap(find.text('За новизною'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('За оцінкою TMDB'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpAndSettle();
    expect(seen.last.queryParameters['sort_by'], 'vote_average.desc');

    // Сторінки TMDB зібрано разом і впорядковано за IMDb.
    await tester.tap(find.text('За оцінкою TMDB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('За оцінкою IMDb'));
    await wait(tester);
    expect(
      [
        for (final tile in tester.widgetList<CatalogTile>(
          find.byType(CatalogTile),
        ))
          (tile.title.title, tile.note),
      ],
      [
        ('Вонка', 'IMDb 9.0'),
        ('Дюна', 'IMDb 8.5'),
        ('Дюна: Частина друга', null),
      ],
    );

    await tester.tap(find.text('Серіали'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Нічого не знайдено'), findsOneWidget);
    expect(seen.last.queryParameters['with_genres'], '10765');

    await tester.tap(find.text('Фільми').last);
    await wait(tester);
    await tester.tap(find.text('Дюна').last);
    await tester.pumpAndSettle();
    expect(find.byType(TitlePage), findsOneWidget);
    await wait(tester);
  });

  testWidgets('ключові слова розгортаються й ведуть до добірки', (
    tester,
  ) async {
    final seen = <Uri>[];
    await pumpApp(tester, tmdb: fakeTmdb(seen: seen));
    await tester.tap(find.byType(PosterTile).first);
    await tester.pumpAndSettle();
    await wait(tester);
    expect(find.text('Ключові слова'), findsOneWidget);
    expect(find.text('aftercreditsstinger'), findsNothing);
    expect(find.text('word 13'), findsNothing);
    await tester.tap(find.text('Ще 4'));
    await tester.pumpAndSettle();
    expect(find.text('word 13'), findsOneWidget);
    expect(find.textContaining('Ще '), findsNothing);

    await tester.tap(find.text('за книгою'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpAndSettle();
    expect(find.byType(CatalogPage), findsOneWidget);
    expect(
      seen.where((uri) => uri.queryParameters['with_keywords'] == '818'),
      isNotEmpty,
    );
    expect(find.text('Серіали'), findsOneWidget);
  });

  testWidgets('до жанру й фільму добірки можна дійти пультом', (tester) async {
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await wait(tester);
    }

    await pumpApp(
      tester,
      size: const Size(960, 540),
      tv: true,
      tmdb: fakeTmdb(),
    );
    await wait(tester);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.select);
    expect(find.byType(CatalogPage), findsOneWidget);
    await press(LogicalKeyboardKey.select);
    expect(find.byType(CatalogPage), findsNothing);
    expect(find.byType(TitlePage), findsOneWidget);
  });
}
