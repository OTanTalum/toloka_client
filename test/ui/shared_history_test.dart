import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/sync/pairing.dart';
import 'package:toloka_client/sync/server_client.dart';
import 'package:toloka_client/ui/common/device.dart';
import 'package:toloka_client/ui/home/home_page.dart';
import 'package:toloka_client/ui/library/library_state.dart';
import 'package:toloka_client/ui/library/shared_history.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/settings/pairing_dialogs.dart';

import '../sync/fake_server.dart';
import 'pump_app.dart';

/// Перевірити обмін зі справжнім сервером:
/// `KINOTOLOKA_SERVER=http://127.0.0.1:8787 flutter test <цей файл>`.
final _real = Platform.environment['KINOTOLOKA_SERVER'];

WatchEntry _entry(int minute, {String film = 'Дюна', required int ago}) {
  final release = describeRelease(
    id: film,
    source: 'demo',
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
  late FakeServer server;
  setUp(() {
    server = FakeServer();
    if (_real != null) HttpOverrides.global = null;
  });

  ProviderContainer device([String name = 'Пристрій']) {
    final db = memoryDatabase();
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        dioProvider.overrideWithValue(_real == null ? server.dio : Dio()),
        serverUrlProvider.overrideWith(
          (_) => _real == null ? FakeServer.url : Uri.parse(_real!),
        ),
        deviceNameProvider.overrideWith((_) => name),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return container;
  }

  Future<void> sync(ProviderContainer device) =>
      device.read(sharedHistoryProvider.notifier).sync();
  Future<void> watch(ProviderContainer device, WatchEntry entry) =>
      device.read(libraryProvider.notifier).saveEntry(entry);
  Future<List<(String, int)>> history(ProviderContainer device) async => [
    for (final e in (await device.read(libraryProvider.future)).history)
      (e.release.id, e.position.inMinutes),
  ];
  Future<List<String>> devices(ProviderContainer device) async {
    device.invalidate(devicesProvider);
    return [for (final d in await device.read(devicesProvider.future)) d.name];
  }

  /// [added] набирає код, показаний на [old].
  Future<void> pair(ProviderContainer old, ProviderContainer added) async {
    final offer = await PairingOffer.create(
      (await old.read(serverClientProvider.future))!,
    );
    expect(await offer.claim(), isNull);
    final request = await PairingRequest.send(
      (await added.read(serverClientProvider.future))!,
      offer.code,
      await added.read(deviceNameProvider.future),
    );
    expect(await request.result(), isNull);
    final claim = (await offer.claim())!;
    expect(claim.name, await added.read(deviceNameProvider.future));
    await offer.accept(claim);
    await old.read(sharedHistoryProvider.notifier).sync(register: true);
    await added
        .read(sharedHistoryProvider.notifier)
        .join((await request.result())!);
  }

  test('новий пристрій отримує історію, а старий — його', () async {
    final computer = device("Комп'ютер");
    final tv = device('Телевізор');
    await watch(computer, _entry(47, ago: 100));
    await watch(tv, _entry(5, ago: 500));
    await watch(tv, _entry(9, film: 'Вонка', ago: 600));
    await sync(computer);
    await sync(tv);
    expect(await history(tv), hasLength(2));
    await pair(computer, tv);
    await sync(computer);
    const expected = [('Дюна', 47), ('Вонка', 9)];
    expect(await history(tv), expected);
    expect(await history(computer), expected);
    expect(await devices(computer), ["Комп'ютер", 'Телевізор']);
    expect(await devices(tv), ['Телевізор', "Комп'ютер"]);

    await watch(tv, _entry(60, ago: 0));
    await sync(tv);
    await sync(computer);
    expect((await history(computer)).first, ('Дюна', 60));
    // Попередній акаунт телевізора вже нікому не потрібен.
    if (_real == null) expect(server.accounts, hasLength(1));
  });

  test('запис із майбутнього не перемагає новіших', () async {
    final computer = device("Комп'ютер");
    final tv = device('Телевізор');
    await sync(computer);
    await sync(tv);
    await pair(computer, tv);
    // Годинник телевізора поспішав на добу, а потім виправився.
    await watch(tv, _entry(5, ago: -86400));
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    await watch(computer, _entry(30, ago: 0));
    await sync(computer);
    await sync(tv);
    await sync(computer);
    expect(await history(computer), [('Дюна', 30)]);
    expect(await history(tv), [('Дюна', 30)]);
    // Далі телевізор знову нарівні з іншими.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await watch(tv, _entry(45, ago: 0));
    await sync(tv);
    await sync(computer);
    expect(await history(computer), [('Дюна', 45)]);
  });

  test('різні люди не бачать історії одне одного', () async {
    final oleh = device();
    final friend = device();
    await watch(oleh, _entry(47, ago: 100));
    await sync(oleh);
    await sync(friend);
    expect(await history(friend), isEmpty);
    if (_real != null) return;
    // Без історії акаунта на сервері немає.
    expect(server.accounts, hasLength(1));
    expect('${server.requests}', isNot(contains('Дюна')));
  });

  test('від’єднаний пристрій лишається з власною історією', () async {
    final phone = device();
    final lost = device('Загублений');
    await watch(phone, _entry(47, ago: 100));
    await pair(phone, lost);
    final server = (await phone.read(accountServerProvider.future))!;
    final target = (await server.devices()).singleWhere((d) => !d.own);
    await server.remove(target.id);
    await watch(phone, _entry(50, ago: 0));
    await sync(phone);
    await sync(lost);
    expect(lost.read(sharedHistoryProvider).detached, isTrue);
    await sync(lost);
    expect(await history(lost), [('Дюна', 47)]);
    expect(await devices(phone), ['Пристрій']);
    await watch(lost, _entry(1, film: 'Чужий', ago: 0));
    await sync(lost);
    await sync(phone);
    expect(await history(phone), [('Дюна', 50)]);
  });

  test('чужа відмова не стирає акаунта', () async {
    final phone = device();
    await watch(phone, _entry(47, ago: 100));
    await sync(phone);
    final account = await phone.read(accountProvider.future);
    // Так відповідає портал Wi-Fi, а не сервер.
    server.failure = 403;
    await sync(phone);
    final state = phone.read(sharedHistoryProvider);
    expect((state.detached, state.problem), (false, ServerProblem.other));
    // Позначка іншого пристрою теж не підходить.
    server.failure = null;
    final client = (await phone.read(serverClientProvider.future))!;
    server.accounts.values.single.removed[account.device] = await client
        .removalMark('00' * 16);
    await sync(phone);
    expect(phone.read(sharedHistoryProvider).detached, isFalse);
    expect(await phone.read(accountProvider.future), same(account));
  }, skip: _real != null);

  test('очищення діє на всіх пристроях', () async {
    final computer = device();
    final tv = device();
    await watch(computer, _entry(47, ago: 100));
    await pair(computer, tv);
    expect(await history(tv), hasLength(1));
    await tv.read(libraryProvider.notifier).clearHistory();
    await sync(tv);
    await sync(computer);
    expect(await history(computer), isEmpty);
  });

  test('надсилається лише нове', () async {
    final computer = device();
    await watch(computer, _entry(1, ago: 100));
    await sync(computer);
    await sync(computer);
    final sent = [
      for (final r in server.requests)
        if (r.path == '/v2/sync') r.body! as Map,
    ];
    expect([for (final r in sent) (r['records'] as List).length], [1, 0]);
    // Назву пристрою сервер уже знає.
    expect(sent.last['name'], isEmpty);
  }, skip: _real != null);

  test('якщо сервер утратив дані, історія надсилається знову', () async {
    final computer = device();
    await watch(computer, _entry(1, ago: 100));
    await sync(computer);
    server.accounts.clear();
    server.accounts['зайнято'] = FakeAccountData(1);
    await sync(computer);
    expect(server.accounts.values.last.records, hasLength(1));
  }, skip: _real != null);

  test('підмінена позначка очищення не стирає історії', () async {
    final computer = device();
    await watch(computer, _entry(47, ago: 100));
    await sync(computer);
    server.accounts.values.single.cleared = {
      'at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'blob': 'AAAA',
    };
    await sync(computer);
    expect(await history(computer), hasLength(1));
  }, skip: _real != null);

  test('без зв’язку історія лишається й надсилається згодом', () async {
    final computer = device();
    server.failure = 0;
    await watch(computer, _entry(47, ago: 0));
    await sync(computer);
    expect(
      computer.read(sharedHistoryProvider).problem?.text,
      'сервер не відповідає',
    );
    server.failure = null;
    await sync(computer);
    expect(server.accounts.values.single.records, hasLength(1));
  }, skip: _real != null);

  Future<void> openSettings(WidgetTester tester, {required bool tv}) async {
    await pumpApp(
      tester,
      tv: tv,
      size: tv ? const Size(960, 540) : const Size(412, 915),
      serverUrl: FakeServer.url,
      overrides: [
        dioProvider.overrideWithValue(server.dio),
        deviceNameProvider.overrideWith((_) => 'Телефон'),
      ],
    );
    ProviderScope.containerOf(tester.element(find.byType(HomePage)))
        .read(homeTabProvider.notifier)
        .open(HomeTab.settings);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final tv in [false, true]) {
    testWidgets('пристрій додається й від’єднується, tv: $tv', (tester) async {
      await openSettings(tester, tv: tv);
      await tester.scrollUntilVisible(
        find.text('Додати пристрій'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, find.text('Додати пристрій'));
      expect(find.text('123 456'), findsOneWidget);

      final other = device('Телевізор');
      final request = (await tester.runAsync(
        () async => PairingRequest.send(
          (await other.read(serverClientProvider.future))!,
          '123456',
          'Телевізор',
        ),
      ))!;
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Додати «Телевізор»?'), findsOneWidget);
      await tester.tap(find.text('Додати'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () async => other
            .read(sharedHistoryProvider.notifier)
            .join((await request.result())!),
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Телевізор'), findsOneWidget);

      await tap(tester, find.text('Телевізор'));
      await tester.tap(find.text('Від’єднати'));
      await tester.pumpAndSettle();
      expect(find.text('Телевізор'), findsNothing);
      other.dispose();
    }, skip: _real != null);
  }

  testWidgets('код із посилання питає, чи пристрій свій', (tester) async {
    await openSettings(tester, tv: false);
    showJoinAccount(
      tester.element(find.byType(HomePage)),
      code: '000000',
    ).ignore();
    await tester.pumpAndSettle();
    expect(find.text('000000'), findsOneWidget);
    expect(find.text('Це ваш пристрій?'), findsOneWidget);
    // Випадкове натискання має скасувати, а не віддати історію.
    expect(
      Focus.of(tester.element(find.text('Скасувати'))).hasPrimaryFocus,
      isTrue,
    );
    await tester.tap(find.text('Підключити'));
    await tester.pumpAndSettle();
    expect(find.text('Код неправильний або вже не діє'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '12');
    await tester.tap(find.text('Підключити'));
    await tester.pumpAndSettle();
    expect(find.text('У коді має бути 6 цифр'), findsOneWidget);
  }, skip: _real != null);

  testWidgets('те саме посилання спрацьовує щоразу', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('toloka_client/links'),
      (_) async => null,
    );
    await openSettings(tester, tv: false);
    for (var i = 0; i < 2; i++) {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'toloka_client/links',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('open', 'kinotoloka://pair/123456'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.text('Це ваш пристрій?'), findsOneWidget);
      await tester.tap(find.text('Скасувати'));
      await tester.pumpAndSettle();
    }
  }, skip: _real != null);

  testWidgets('без сервера розділу немає', (tester) async {
    await pumpApp(tester);
    await openTab(tester, 'Налаштування');
    expect(find.text('Мої пристрої'), findsNothing);
  });
}
