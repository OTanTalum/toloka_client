import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/sync/history_server.dart';
import 'package:toloka_client/ui/home/home_page.dart';
import 'package:toloka_client/ui/library/library_state.dart';
import 'package:toloka_client/ui/library/shared_history.dart';
import 'package:toloka_client/ui/providers.dart';

import 'pump_app.dart';

final _access = ServerAccess.parse('home', '12345678901234567890')!;

/// Ті самі правила, що й у справжнього сервера, але без номерів змін.
class _Server extends HistoryServer {
  _Server() : super(Dio());

  final entries = <String, Map<String, Object?>>{};
  int clearedAt = 0;
  int revision = 0;
  ServerProblem? problem;
  final requests = <Map<String, Object?>>[];

  @override
  Future<Map<String, Object?>> sync(
    ServerAccess access,
    Map<String, Object?> request,
  ) async {
    if (problem case final problem?) throw ServerException(problem);
    requests.add(request);
    bool cleared(Map<String, Object?> e) =>
        (e['watchedAt']! as int) <= clearedAt;
    if (request['clearedAt']! as int > clearedAt) {
      clearedAt = request['clearedAt']! as int;
      entries.removeWhere((_, e) => cleared(e));
    }
    for (final e in request['entries']! as List<Map<String, Object?>>) {
      final key = '${e['releaseId']}/${e['fileName']}';
      final saved = entries[key]?['watchedAt'] as int? ?? 0;
      if (!cleared(e) && e['watchedAt']! as int > saved) entries[key] = e;
    }
    return {
      'revision': ++revision,
      'clearedAt': clearedAt,
      'entries': [...entries.values],
    };
  }
}

WatchEntry _entry(int minute, {String film = 'Дюна', required int ago}) {
  final release = describeRelease(
    id: film,
    source: 'utp',
    title: '$film (2021) 1080p',
    sourceUrl: Uri.parse('https://example.com/1'),
  );
  return WatchEntry(
    group: groupReleases([release]).single,
    release: release,
    fileName: 'film.mkv',
    position: Duration(minutes: minute),
    duration: const Duration(minutes: 100),
    watchedAt: DateTime.now().subtract(Duration(seconds: ago)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  setUp(() => server = _Server());

  ProviderContainer device() {
    final db = memoryDatabase();
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        historyServerProvider.overrideWithValue(server),
        historyAccessStoreProvider.overrideWithValue(MemoryTokens()),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    container.listen(sharedHistoryProvider, (_, _) {});
    return container;
  }

  Future<void> connect(ProviderContainer device) async => expect(
    await device.read(sharedHistoryProvider.notifier).connect(_access),
    isNull,
  );
  Future<void> sync(ProviderContainer device) =>
      device.read(sharedHistoryProvider.notifier).sync();
  Future<void> watch(ProviderContainer device, WatchEntry entry) =>
      device.read(libraryProvider.notifier).saveEntry(entry);
  Future<List<(String, int)>> history(ProviderContainer device) async => [
    for (final e in (await device.read(libraryProvider.future)).history)
      (e.release.id, e.position.inMinutes),
  ];

  test('фільм продовжується на іншому пристрої з новішого місця', () async {
    final computer = device();
    final tv = device();
    await watch(computer, _entry(47, ago: 100));
    await watch(tv, _entry(5, ago: 500));
    await watch(tv, _entry(9, film: 'Вонка', ago: 600));
    await connect(computer);
    await connect(tv);
    await sync(computer);
    const expected = [('Дюна', 47), ('Вонка', 9)];
    expect(await history(tv), expected);
    expect(await history(computer), expected);

    await watch(tv, _entry(60, ago: 0));
    await sync(tv);
    await sync(computer);
    expect((await history(computer)).first, ('Дюна', 60));
  });

  test('надсилається лише нове', () async {
    final computer = device();
    await watch(computer, _entry(1, ago: 100));
    await connect(computer);
    await sync(computer);
    expect(
      [for (final r in server.requests) (r['entries']! as List).length],
      [1, 0],
    );
    expect(server.requests.last['since'], 1);
  });

  test('очищення діє на всіх пристроях', () async {
    final computer = device();
    final tv = device();
    await watch(computer, _entry(47, ago: 100));
    await connect(computer);
    await connect(tv);
    expect(await history(tv), hasLength(1));
    await tv.read(libraryProvider.notifier).clearHistory();
    await sync(tv);
    await sync(computer);
    expect(await history(computer), isEmpty);
    expect(server.entries, isEmpty);
  });

  test('нове підключення не видаляє зібраної раніше історії', () async {
    server.clearedAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 10;
    final phone = device();
    await watch(phone, _entry(47, ago: 100));
    await connect(phone);
    await sync(phone);
    expect(await history(phone), [('Дюна', 47)]);
  });

  test('зміна під час обміну надсилається одразу після нього', () async {
    final computer = device();
    await connect(computer);
    final running = sync(computer);
    await watch(computer, _entry(47, ago: 0));
    await sync(computer);
    await running;
    expect(server.entries, hasLength(1));
  });

  test('без зв’язку історія лишається й надсилається згодом', () async {
    final computer = device();
    await connect(computer);
    server.problem = ServerProblem.unreachable;
    await watch(computer, _entry(47, ago: 0));
    await sync(computer);
    final state = computer.read(sharedHistoryProvider).value!;
    expect(state.problem, ServerProblem.unreachable);
    expect(state.syncedAt, isNotNull);
    server.problem = null;
    await sync(computer);
    expect(server.entries, hasLength(1));
  });

  for (final tv in [false, true]) {
    testWidgets('сервер підключається в налаштуваннях, tv: $tv', (
      tester,
    ) async {
      final tokens = MemoryTokens();
      await pumpApp(
        tester,
        tv: tv,
        historyAccess: tokens,
        overrides: [historyServerProvider.overrideWithValue(server)],
      );
      ProviderScope.containerOf(tester.element(find.byType(HomePage)))
          .read(homeTabProvider.notifier)
          .open(HomeTab.settings);
      await tester.pumpAndSettle();
      Future<void> type(String label, String text) async {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, text);
      }

      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await type('Адреса сервера', '192.168.1.10');
      await type('Код, 20 цифр', '123');
      await tap('Підключити');
      expect(find.textContaining('перевірте адресу й код'), findsOneWidget);

      await type('Код, 20 цифр', '1234 5678 9012 3456 7890');
      server.problem = ServerProblem.wrongCode;
      await tap('Підключити');
      expect(find.text('Сервер: код не підходить'), findsOneWidget);
      expect(tokens.token, isNull);

      server.problem = null;
      await tap('Підключити');
      expect(find.textContaining('Сервер: оновлено о'), findsOneWidget);
      expect(tokens.token, contains('192.168.1.10:8787'));

      await tap('Відключити');
      expect(find.text('Сервер: не підключено'), findsOneWidget);
      expect(tokens.token, isNull);
    });
  }
}
