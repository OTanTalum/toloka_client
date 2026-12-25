import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/advisor/similarity.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/ui/advisor/advisor_page.dart';
import 'package:toloka_client/ui/advisor/advisor_state.dart';
import 'package:toloka_client/ui/common/catalog_tile.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import '../advisor/fake_catalog.dart';
import 'pump_app.dart';

ProviderContainer container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AdvisorPage)));

Finder tile(String title) => find.bySemanticsLabel(RegExp('^$title, '));

Future<void> open(
  WidgetTester tester, {
  Tmdb? tmdb,
  Size size = const Size(390, 844),
  bool tv = false,
  bool desktop = false,
}) async {
  await pumpApp(
    tester,
    size: size,
    tv: tv,
    desktop: desktop,
    tmdb: tmdb ?? fakeCatalog().$1,
    // Жодного з цих фільмів на трекерах немає.
    overrides: [availabilityProvider.overrideWith((ref, _) async => null)],
  );
  await tester.tap(
    tv ? find.byIcon(Icons.theaters_outlined) : find.text('Радник'),
  );
  await tester.pumpAndSettle();
}

Future<void> pick(WidgetTester tester, String title) async {
  await tester.scrollUntilVisible(
    tile(title),
    150,
    scrollable: find
        .descendant(
          of: find.byType(CustomScrollView).last,
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(tile(title).first);
  await tester.pumpAndSettle();
}

Future<void> start(WidgetTester tester) async {
  await tester.tap(find.textContaining('Підібрати схожі'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('вибір, список за схожістю і повернення', (tester) async {
    await open(tester, size: const Size(390, 1600));
    await pick(tester, 'Соляріс');
    await pick(tester, 'Космос');
    expect(find.text('Підібрати схожі · 2'), findsOne);
    await start(tester);

    // Найсхожіше на банері, решта окремими блоками.
    expect(find.text('найсхожіше'), findsOne);
    expect(find.text('Близький'), findsOne);
    expect(
      tester.getTopLeft(find.text('Середній').last).dy,
      lessThan(tester.getTopLeft(find.text('Далекий').last).dy),
    );
    expect(find.byType(LockedImage), findsNWidgets(4));
    expect(find.textContaining('немає торенту'), findsNWidgets(4));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Підібрати схожі · 2'), findsOne);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AdvisorPage), findsNothing);
  });

  testWidgets('фільми й серіали розділено', (tester) async {
    await open(tester, size: const Size(390, 1600));
    await pick(tester, 'Соляріс');
    await pick(tester, 'Станція');
    await start(tester);
    double top(String text) => tester.getTopLeft(find.text(text).last).dy;
    // «Фільми» й «Серіали» — і в перемикачі, і заголовками блоків.
    expect(top('Фільми'), lessThan(top('Середній')));
    expect(top('Середній'), lessThan(top('Серіали')));
    expect(top('Серіали'), lessThan(top('Кухня')));

    await tester.tap(find.widgetWithText(ChoiceChip, 'Серіали'));
    await tester.pumpAndSettle();
    expect(find.text('Кухня'), findsWidgets);
    expect(find.text('Середній'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Фільми'));
    await tester.pumpAndSettle();
    expect(find.text('Середній'), findsWidgets);
    expect(find.text('Кухня'), findsNothing);
  });

  testWidgets('шостий фільм не додається', (tester) async {
    await open(tester);
    for (final title in ['Соляріс', 'Космос', 'Близький', 'Далекий']) {
      await pick(tester, title);
    }
    await pick(tester, 'Середній');
    await pick(tester, 'Короткий');
    expect(find.textContaining('Уже вибрано 5 назв'), findsOne);
    expect(container(tester).read(advisorProvider).picks, hasLength(5));
    // Вибраний фільм прибирається повторним натисканням.
    await pick(tester, 'Середній');
    expect(container(tester).read(advisorProvider).picks, hasLength(4));
  });

  testWidgets('ваги пересортовують список без запитів', (tester) async {
    final (tmdb, seen) = fakeCatalog();
    await open(tester, tmdb: tmdb);
    await pick(tester, 'Соляріс');
    await start(tester);
    final before = container(tester).read(advisorProvider).ranking!;
    final requests = seen.length;
    await tester.tap(find.text('Важливе'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Важливо').at(Trait.director.index));
    await tester.pumpAndSettle();
    final state = container(tester).read(advisorProvider);
    expect(state.preferences, {Trait.director: Importance.high});
    expect(
      state.ranking!.first.score(state.preferences),
      isNot(before.first.score(const {})),
    );
    expect(seen, hasLength(requests));
  });

  testWidgets('пояснення схожості', (tester) async {
    await open(tester);
    await pick(tester, 'Соляріс');
    await start(tester);
    await tester.tap(find.text('Чому саме він'));
    await tester.pumpAndSettle();
    expect(find.text('Режисер А: «Соляріс»'), findsOne);
    expect(find.text('Перевірити ще раз'), findsOne);
    expect(find.byType(TitlePage), findsNothing);
  });

  testWidgets('збій видно, вибір лишається', (tester) async {
    var offline = false;
    await open(tester, tmdb: fakeCatalog(offline: () => offline).$1);
    await pick(tester, 'Соляріс');
    offline = true;
    await start(tester);
    expect(find.textContaining('Не вдалося підібрати'), findsOne);
    expect(find.text('Підібрати схожі · 1'), findsOne);
  });

  testWidgets('збірка без каталогу пояснює, чому порожньо', (tester) async {
    await pumpApp(tester, overrides: [tmdbProvider.overrideWithValue(null)]);
    await openTab(tester, 'Радник');
    expect(find.text('У цій збірці немає каталогу фільмів'), findsOne);
  });

  testWidgets('фокус пульта переходить на новий етап', (tester) async {
    await open(tester, tv: true, size: const Size(960, 540));
    container(tester)
        .read(advisorProvider.notifier)
        .toggle(
          (await tester.runAsync(
            () => container(tester).read(popularFilmsProvider.future),
          ))!.first,
        );
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'Підібрати схожі · 1');
    Focus.of(
      tester.element(find.descendant(of: button, matching: find.byType(Text))),
    ).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    bool focused(String text) => find
        .ancestor(
          of: find.text(text),
          matching: find.byElementPredicate(
            (e) => e == FocusManager.instance.primaryFocus?.context,
          ),
        )
        .evaluate()
        .isNotEmpty;
    expect(focused('Чому саме він'), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused('Змінити'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    // Ваги змінюються пультом.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(container(tester).read(advisorProvider).preferences, {
      Trait.genres: Importance.none,
    });
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(focused('Підібрати схожі · 1'), isTrue);
  });

  for (final (name, size, desktop) in [
    ('телефон 320', const Size(320, 640), false),
    ('телефон боком', const Size(740, 360), false),
    ('планшет', const Size(800, 1280), false),
    ('Windows', const Size(1440, 900), true),
  ]) {
    testWidgets('великий шрифт вміщується: $name', (tester) async {
      await open(tester, size: size, desktop: desktop);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      await tester.pumpAndSettle();
      await pick(tester, 'Соляріс');
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, 2000),
      );
      await tester.pumpAndSettle();
      await start(tester);
      expect(find.text('найсхожіше'), findsOne);
      await tester.ensureVisible(find.text('Важливе'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Важливе'));
      await tester.pumpAndSettle();
      expect(find.text('На що зважати'), findsOne);
    });
  }
}
