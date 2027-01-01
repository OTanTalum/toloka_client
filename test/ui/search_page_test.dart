import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/player/player_page.dart';
import 'package:toloka_client/ui/search/search_state.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import 'pump_app.dart';

Future<void> openTile(WidgetTester tester, [int index = 0]) async {
  await tester.ensureVisible(find.byType(PosterTile).at(index));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(PosterTile).at(index));
  await tester.pumpAndSettle();
}

Future<void> openMenu(WidgetTester tester, String action) async {
  await tester.tap(find.byTooltip('Інші дії').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

/// Кожна сторінка видачі має один фільм.
class PagedSite extends DemoSource {
  PagedSite(this.pages);

  final int pages;
  final requested = <String?>[];

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    requested.add(cursor);
    final page = int.parse(cursor ?? '0');
    return SourcePage([
      describeRelease(
        id: '$page',
        source: id,
        title: 'Фільм $page / Film $page (${2000 + page}) 1080p',
        sourceUrl: Uri.https('a.test'),
      ),
    ], nextCursor: page + 1 < pages ? '${page + 1}' : null);
  }
}

void main() {
  testWidgets('один фільм — одна плитка, роздачі всередині', (tester) async {
    await pumpApp(tester);
    await openTab(tester, 'Пошук');
    expect(find.text('Введіть назву фільму або серіалу'), findsOneWidget);
    await search(tester, 'дюна 2021');
    expect(find.byType(PosterTile), findsOneWidget);

    await openTile(tester);
    expect(find.byType(ReleaseRow), findsNWidgets(4));
    expect(find.text('Дивитися · 4K · 58,4 ГБ'), findsOneWidget);
  });

  testWidgets('інша якість вибирається з панелі біля кнопки', (tester) async {
    await pumpApp(tester);
    await search(tester, 'дюна 2021');
    await openTile(tester);
    await tester.tap(find.text('Інша якість'));
    await tester.pumpAndSettle();
    // Роздач чотири, а якостей три: з двох 1080p лишається менша.
    final tiles = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(ListTile),
    );
    expect(tiles, findsNWidgets(3));
    expect(find.text('9,8 ГБ · роздають: 5'), findsOneWidget);
    await tester.tap(tiles.last);
    await tester.pumpAndSettle();
    final player = tester.widget<PlayerPage>(find.byType(PlayerPage));
    expect(player.release.id, 'dune-720');
  });

  testWidgets('для однієї якості вибору немає', (tester) async {
    await pumpApp(tester);
    await search(tester, 'чорнобиль');
    await openTile(tester);
    // 31,5 ГБ — це весь сезон, а не серія.
    expect(find.text('Дивитися · 1080p'), findsOneWidget);
    expect(find.text('Інша якість'), findsNothing);
  });

  testWidgets('фільтр якості з панелі та чип для скидання', (tester) async {
    await pumpApp(tester);
    await search(tester, 'дюна');
    expect(find.byType(PosterTile), findsNWidgets(3));
    await tester.tap(find.text('Фільтри'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'SD'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(PosterTile), findsOneWidget);

    await tester.tap(find.byTooltip('Прибрати фільтр'));
    await tester.pumpAndSettle();
    expect(find.byType(PosterTile), findsNWidgets(3));
  });

  testWidgets('фільтри року й сезону вибираються із сітки', (tester) async {
    await pumpApp(tester);
    await search(tester, 'дюна');
    await tester.tap(find.text('Фільтри'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('До року'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.widgetWithText(TextButton, '1984'),
      200,
      scrollable: find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.widgetWithText(TextButton, '1984'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Роки: до 1984'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byType(PosterTile), findsOneWidget);

    // Повторно відкрита сітка показує вибране, «Будь-який рік» скидає.
    await tester.tap(find.text('Фільтри'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'До 1984'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, '1984'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Будь-який рік'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Будь-який сезон'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '2'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.textContaining('Роки: '), findsNothing);
    expect(find.text('Сезон 2'), findsOneWidget);
    expect(find.byType(PosterTile), findsNothing);
  });

  testWidgets('межі років не міняються місцями', (tester) async {
    await pumpApp(tester);
    await search(tester, 'дюна');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TextField)),
    );
    container.read(searchProvider.notifier).setYears((from: 2019, to: 2020));
    await tester.pumpAndSettle();
    expect(find.text('Роки: 2019–2020'), findsOneWidget);
    await tester.tap(find.text('Фільтри'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Від 2019'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '2022'));
    await tester.pumpAndSettle();
    expect(container.read(searchProvider).filters.years, (
      from: 2022,
      to: 2022,
    ));
    expect(find.text('Рік: 2022'), findsOneWidget);
  });

  testWidgets('сортування впорядковує вже знайдене', (tester) async {
    await pumpApp(tester);
    await search(tester, 'дюна');
    List<int?> years() => [
      for (final tile in tester.widgetList<PosterTile>(find.byType(PosterTile)))
        tile.group.year,
    ];
    final before = years();
    await tester.tap(find.text('За якістю'));
    await tester.pumpAndSettle();
    expect(find.textContaining('За оцінкою'), findsNothing);
    await tester.tap(find.text('За новизною'));
    await tester.pumpAndSettle();
    expect(find.text('За новизною'), findsOneWidget);
    expect(years(), before.toList()..sort((a, b) => b!.compareTo(a!)));
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('фільтр дати ховає невідому дату', (tester) async {
    await pumpApp(tester);
    await search(tester, 'дюна 2021');
    ProviderScope.containerOf(tester.element(find.byType(TextField)))
        .read(searchProvider.notifier)
        .setAddedFrom(DateTime(2026, 12, 10));
    await tester.pumpAndSettle();
    expect(find.text('Від 10.12.2026'), findsOneWidget);
    expect(
      ProviderScope.containerOf(tester.element(find.byType(TextField)))
          .read(searchProvider)
          .result!
          .releases,
      hasLength(2),
    );
  });

  testWidgets('календар відкривається українською', (tester) async {
    await pumpApp(tester);
    await openTab(tester, 'Пошук');
    await tester.tap(find.text('Фільтри'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Будь-яка дата'));
    await tester.pumpAndSettle();
    expect(find.text('Додано не раніше'), findsOneWidget);
    expect(find.text('Скасувати'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Від '), findsWidgets);
  });

  testWidgets('порожня видача та останні запити', (tester) async {
    await pumpApp(tester);
    await search(tester, 'немає такого');
    expect(find.text('Нічого не знайдено'), findsOneWidget);
    await search(tester, '');
    expect(find.text('Останні запити'), findsOneWidget);
    await search(tester, 'sintel');
    expect(find.byType(PosterTile), findsOneWidget);
  });

  testWidgets('колонок більше на ширшому екрані', (tester) async {
    Future<int> columns(Size size) async {
      await pumpApp(tester, size: size);
      await search(tester, 'дюна');
      return {
        for (final e in find.byType(PosterTile).evaluate())
          tester.getTopLeft(find.byWidget(e.widget)).dx,
      }.length;
    }

    expect(await columns(const Size(1280, 800)), 3);
    expect(await columns(const Size(360, 740)), 2);
  });

  testWidgets('збільшений шрифт на вузькому екрані без переповнення', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(320, 640), textScale: 2);
    await search(tester, 'дюна');
    await openTile(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('відкриває сторінку й повідомляє про невдачу', (tester) async {
    final opened = <Uri>[];
    await pumpApp(
      tester,
      opener: (uri) async {
        opened.add(uri);
        return false;
      },
    );
    await search(tester, 'чорнобиль');
    await openTile(tester);
    await openMenu(tester, 'Відкрити сторінку');
    expect(opened.single.path, '/releases/chernobyl-s1');
    expect(find.textContaining('Не вдалося відкрити'), findsOneWidget);
  });

  testWidgets('magnet відкривається в торент-клієнті', (tester) async {
    final opened = <Uri>[];
    await pumpApp(
      tester,
      opener: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    await search(tester, 'sintel');
    await openTile(tester);
    await openMenu(tester, 'Magnet');
    // Відкриті трекери ключа не мають.
    expect(find.text('Не передавайте це посилання іншим'), findsNothing);
    await tester.tap(find.text('Відкрити в торент-клієнті'));
    await tester.pumpAndSettle();
    expect(opened.single.scheme, 'magnet');
  });

  testWidgets('magnet із ключем трекера має попередження', (tester) async {
    await pumpApp(tester, sources: const [KeyedMagnets()]);
    await search(tester, 'sintel');
    await openTile(tester);
    await openMenu(tester, 'Magnet');
    expect(find.text('Не передавайте це посилання іншим'), findsOneWidget);
  });

  testWidgets('без торента показує причину', (tester) async {
    await pumpApp(tester);
    await search(tester, 'чорнобиль');
    await openTile(tester);
    await openMenu(tester, 'Magnet');
    expect(find.textContaining('Не вдалося отримати торент'), findsOneWidget);
  });

  testWidgets('серіал пропонує вибір серії, брак місця пояснено', (
    tester,
  ) async {
    await pumpApp(tester);
    await search(tester, 'sintel');
    await openTile(tester);
    await tester.tap(find.textContaining('Дивитися'));
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.text('Сезон 1, серія 1')).dy;
    expect(
      first,
      lessThan(tester.getTopLeft(find.text('Сезон 1, серія 2')).dy),
    );

    await tester.tap(find.text('Сезон 1, серія 1'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('потрібно 65,5 ГБ, вільно 4,7 ГБ'),
      findsOneWidget,
    );
  });

  testWidgets('вхід у налаштуваннях оновлює пошук і головну', (tester) async {
    await pumpApp(tester, sources: [FakeAccount()]);
    expect(find.text('Тест: потрібен вхід'), findsOneWidget);
    await search(tester, 'sintel');
    expect(find.byType(PosterTile), findsNothing);
    await tester.tap(find.text('Підключити'));
    await tester.pumpAndSettle();
    expect(find.text('Тест: потрібен вхід'), findsOneWidget);

    Future<void> login(String password) async {
      await tester.enterText(find.widgetWithText(TextField, 'Логін'), 'me');
      await tester.enterText(
        find.widgetWithText(TextField, 'Пароль'),
        password,
      );
      await tester.tap(find.text('Увійти'));
      await tester.pumpAndSettle();
    }

    await login('bad');
    expect(find.text('Тест: логін або пароль не прийнято'), findsOneWidget);
    await login('ok');
    expect(find.text('Тест: вхід виконано'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Пароль'), findsNothing);

    await openTab(tester, 'Пошук');
    expect(find.byType(PosterTile), findsOneWidget);
    await openTab(tester, 'Головна');
    expect(find.text('Останні релізи: фільми'), findsOneWidget);
  });

  testWidgets('наступні сторінки вантажить кнопка, знову питає «Оновити»', (
    tester,
  ) async {
    final site = PagedSite(5);
    // Між сторінками є пауза, а анімацій тоді немає.
    Future<void> pages() async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
    }

    await pumpApp(tester, sources: [site]);
    await search(tester, 'фільм');
    await pages();
    expect(site.requested, [null, '1', '2']);
    expect(find.byType(PosterTile), findsNWidgets(3));

    await tester.ensureVisible(find.text('Шукати далі'));
    await tester.tap(find.text('Шукати далі'));
    await pages();
    expect(site.requested, [null, '1', '2', '3', '4']);
    expect(find.byType(PosterTile), findsNWidgets(5));
    expect(find.text('Шукати далі'), findsNothing);

    // Той самий запит бере збережене, і сторінка фільму нічого не шукає.
    await search(tester, 'фільм');
    await openTile(tester);
    expect(site.requested, hasLength(5));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Оновити'));
    await tester.tap(find.text('Оновити'));
    await pages();
    expect(site.requested, hasLength(8));
  });

  testWidgets('фільтр типу вибирає серед уже знайденого', (tester) async {
    await pumpApp(tester);
    await search(tester, 'дюна');
    expect(find.text('Знайдено: 3'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Серіали'));
    await tester.pumpAndSettle();
    expect(find.text('Нічого не знайдено'), findsOneWidget);
    await search(tester, 'чорнобиль');
    expect(find.text('Знайдено: 1'), findsOneWidget);
  });
}
