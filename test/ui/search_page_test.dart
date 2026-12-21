import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/main.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/torrent/torrent_data.dart';
import 'package:toloka_client/torrent/torrent_player.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/release_card.dart';
import 'package:toloka_client/ui/search_state.dart';

/// Приймає лише пароль «ok»; без входу пошук недоступний.
class FakeAccount extends DemoSource implements AccountSource {
  bool signedIn = false;

  @override
  String get displayName => 'Тест';
  @override
  Future<void> verify() async {
    if (!signedIn) throw const SourceException(SourceStatus.authRequired);
  }

  @override
  Future<void> login(String username, String password) async {
    signedIn = password == 'ok';
    await verify();
  }

  @override
  Future<void> logout() async => signedIn = false;

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    await verify();
    return super.search(query, cancel: cancel);
  }
}

class FakePlayer implements TorrentPlayer {
  const FakePlayer();

  @override
  Future<List<TorrentVideo>> open(TorrentData data) async => [
    (index: 7, name: 'S01E02.mkv', size: 2000000000),
    (index: 3, name: 'S01E01.mkv', size: 1000000000),
  ];
  @override
  Future<Uri> stream(int fileIndex) => throw PlatformException(
    code: 'no_space',
    details: {'needed': 65500000000, 'free': 4700000000},
  );
  @override
  Future<TorrentStats> stats() => throw UnimplementedError();
  @override
  Future<void> close() async {}
}

Future<void> pumpApp(
  WidgetTester tester, {
  Size size = const Size(1280, 2400),
  double textScale = 1,
  LinkOpener? opener,
  List<ReleaseSource> sources = const [DemoSource()],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sourcesProvider.overrideWithValue(sources),
        torrentPlayerProvider.overrideWithValue(const FakePlayer()),
        if (opener != null) linkOpenerProvider.overrideWithValue(opener),
      ],
      child: const ReleaseSearchApp(),
    ),
  );
}

Future<void> search(WidgetTester tester, String title) async {
  await tester.enterText(find.byType(TextField), title);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('показує варіанти фільму й фільтрує за якістю', (tester) async {
    await pumpApp(tester);
    expect(find.text('Введіть назву, щоб знайти релізи'), findsOneWidget);

    await search(tester, 'дюна 2021');
    expect(find.byType(ReleaseCard), findsNWidgets(4));
    expect(find.text('Додано: —'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, '4K'));
    await tester.pumpAndSettle();
    expect(find.byType(ReleaseCard), findsOneWidget);
    expect(find.text('Розмір: 58,4 ГБ'), findsOneWidget);
  });

  testWidgets('фільтр дати ховає невідому дату, скидання повертає', (
    tester,
  ) async {
    await pumpApp(tester);
    await search(tester, 'дюна 2021');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TextField)),
    );
    container
        .read(searchProvider.notifier)
        .setAddedFrom(DateTime(2026, 12, 10));
    await tester.pumpAndSettle();
    expect(find.text('Від 10.12.2026'), findsOneWidget);
    expect(find.text('Додано: 10.12.2026'), findsOneWidget);
    expect(find.byType(ReleaseCard), findsNWidgets(2));

    await tester.tap(find.byTooltip('Скинути дату'));
    await tester.pumpAndSettle();
    expect(find.byType(ReleaseCard), findsNWidgets(4));
  });

  testWidgets('календар відкривається українською', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Дата додавання'));
    await tester.pumpAndSettle();
    expect(find.text('Додано не раніше'), findsOneWidget);
    expect(find.text('Скасувати'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Від '), findsOneWidget);
  });

  testWidgets('повідомляє про порожню видачу', (tester) async {
    await pumpApp(tester);
    await search(tester, 'немає такого');
    expect(find.text('Нічого не знайдено'), findsOneWidget);
  });

  testWidgets('планшет має кілька колонок, телефон одну', (tester) async {
    Future<Set<double>> columns(Size size) async {
      await pumpApp(tester, size: size);
      await search(tester, 'дюна');
      return {
        for (final e in find.byType(ReleaseCard).evaluate())
          tester.getTopLeft(find.byWidget(e.widget)).dx,
      };
    }

    expect(await columns(const Size(1280, 800)), hasLength(3));
    expect(await columns(const Size(360, 740)), hasLength(1));
  });

  testWidgets('вузький екран зі збільшеним шрифтом без переповнення', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(320, 640), textScale: 2);
    await search(tester, 'дюна');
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
    await tester.tap(find.text('Відкрити сторінку'));
    await tester.pump();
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
    await tester.tap(find.text('Magnet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Відкрити в торент-клієнті'));
    await tester.pumpAndSettle();
    expect(opened.single.scheme, 'magnet');
  });

  testWidgets('без торента показує причину', (tester) async {
    await pumpApp(tester);
    await search(tester, 'чорнобиль');
    await tester.tap(find.text('Magnet'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Не вдалося отримати торент'), findsOneWidget);
  });

  testWidgets('серіал пропонує вибір серії, брак місця пояснено', (
    tester,
  ) async {
    await pumpApp(tester);
    await search(tester, 'sintel');
    await tester.tap(find.text('Дивитися'));
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.text('S01E01.mkv')).dy;
    expect(first, lessThan(tester.getTopLeft(find.text('S01E02.mkv')).dy));

    await tester.tap(find.text('S01E01.mkv'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('потрібно 65,5 ГБ, вільно 4,7 ГБ'),
      findsOneWidget,
    );
  });

  testWidgets('вхід на вкладці «Акаунти» оновлює пошук', (tester) async {
    await pumpApp(tester, sources: [FakeAccount()]);
    await search(tester, 'sintel');
    expect(find.byType(ReleaseCard), findsNothing);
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

    await tester.tap(find.text('Пошук'));
    await tester.pumpAndSettle();
    expect(find.byType(ReleaseCard), findsOneWidget);
  });

  testWidgets('меню знизу на телефоні й збоку на планшеті', (tester) async {
    await pumpApp(tester, size: const Size(360, 740));
    expect(find.byType(NavigationBar), findsOneWidget);
    await pumpApp(tester, size: const Size(1280, 800));
    await tester.pump();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });
}
