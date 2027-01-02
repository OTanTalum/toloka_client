import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/sources/awards.dart';
import 'package:toloka_client/ui/awards/awards_page.dart';
import 'package:toloka_client/ui/common/catalog_tile.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/providers.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

final _table = AwardsTable.parse(
  '{"updated":"2024-05-01","events":{'
  '"cannes":{"2024":[[2,1,1],[1,0,1]],"2023":[[1,0,1]]},'
  '"oscars":{"2024":[[2,1,1],[1,0,1]]}}}',
);

void main() {
  Future<void> open(
    WidgetTester tester, {
    Future<AwardsTable> Function()? awards,
    Size size = const Size(1280, 2400),
    bool tv = false,
  }) => pumpApp(
    tester,
    size: size,
    tv: tv,
    tmdb: fakeTmdb(byId: true),
    overrides: [
      awardsProvider.overrideWith(
        (_) => awards?.call() ?? Future.value(_table),
      ),
    ],
  );

  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  Map<String, String?> shown(WidgetTester tester) => {
    for (final tile in tester.widgetList<CatalogTile>(find.byType(CatalogTile)))
      tile.title.title: tile.note,
  };

  testWidgets('подія показує учасників, а рік їх змінює', (tester) async {
    await open(tester);
    await tester.tap(find.text('Канни'));
    await wait(tester);
    expect(shown(tester), {'Вонка': 'переможець', 'Дюна': null});
    await tester.tap(find.widgetWithText(ChoiceChip, '2023'));
    await wait(tester);
    expect(shown(tester), {'Дюна': null});
  });

  testWidgets('події відповідають вибраному типу', (tester) async {
    await open(tester);
    expect(find.text('Оскар'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Серіали'));
    await wait(tester);
    expect(find.text('Оскар'), findsNothing);
    expect(find.text('Золотий глобус'), findsOneWidget);
    expect(find.text('Еммі'), findsOneWidget);
    // Ряди жанрів, що наблизилися до екрана, дочекалися своїх запитів.
    await wait(tester);
  });

  testWidgets('після збою можна спробувати ще', (tester) async {
    var broken = true;
    await open(
      tester,
      awards: () async => broken ? throw const FormatException() : _table,
    );
    await tester.tap(find.text('Оскар'));
    await wait(tester);
    expect(find.text('Не вдалося завантажити учасників'), findsOneWidget);
    broken = false;
    await tester.tap(find.text('Спробувати ще'));
    await wait(tester);
    expect(shown(tester), hasLength(2));
    await wait(tester);
  });

  testWidgets('без каталогу TMDB ряду нагород немає', (tester) async {
    await pumpApp(tester);
    expect(find.text('Кінонагороди'), findsNothing);
  });

  testWidgets('пульт відкриває подію й стає на перший фільм', (tester) async {
    await open(tester, size: const Size(960, 540), tv: true);
    await wait(tester);
    TileRail? rail() => FocusManager.instance.primaryFocus!.context!
        .findAncestorWidgetOfExactType<TileRail>();
    for (var i = 0; i < 6 && rail()?.title != 'Кінонагороди'; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(rail()?.title, 'Кінонагороди');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await wait(tester);
    expect(find.byType(AwardsPage), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<CatalogTile>()
          ?.title
          .title,
      'Вонка',
    );
    await wait(tester);
  });
}
