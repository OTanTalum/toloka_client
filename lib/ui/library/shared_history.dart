import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../log.dart';
import '../../sync/account.dart';
import '../../sync/account_server.dart';
import '../../sync/server_client.dart';
import '../common/device.dart';
import '../providers.dart';
import 'library_state.dart';

class SharedHistoryState {
  const SharedHistoryState({
    this.syncedAt,
    this.problem,
    this.detached = false,
  });

  /// null — після запуску обміну ще не було.
  final DateTime? syncedAt;

  /// Чому не вдався останній обмін.
  final ServerProblem? problem;

  /// Пристрій від'єднали з іншого, і тепер у нього власний акаунт.
  final bool detached;
}

/// null — сервера немає.
final accountServerProvider = FutureProvider<AccountServer?>((ref) async {
  final client = await ref.watch(serverClientProvider.future);
  return client == null ? null : AccountServer(client);
}, retry: (_, _) => null);

final sharedHistoryProvider =
    NotifierProvider<SharedHistoryNotifier, SharedHistoryState>(
      SharedHistoryNotifier.new,
    );

/// Обмінюється історією з іншими пристроями акаунта через сервер: після
/// запуску й повернення в застосунок, невдовзі після кожної зміни та щохвилини,
/// щоб побачити чужі.
class SharedHistoryNotifier extends Notifier<SharedHistoryState> {
  static const _period = Duration(minutes: 1);

  /// Плеєр зберігає місце кожні 10 секунд, надсилати можна рідше.
  static const _minPause = Duration(seconds: 15);
  static const _changeDelay = Duration(seconds: 2);
  static const _exitTimeout = Duration(seconds: 2);

  /// Як часто перевіряти, чи не змінилася адреса сервера, що мовчить.
  static const _addressPause = Duration(minutes: 15);

  Timer? _timer;
  Timer? _change;
  DateTime? _startedAt;
  DateTime? _addressAt;
  Future<void>? _running;
  Future<void>? _next;

  /// Акаунт, якому вже повідомлено назву пристрою.
  Account? _named;

  @override
  SharedHistoryState build() {
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(sync()),
      // На Android застосунок за мить можуть зупинити.
      onHide: _flush,
      onExitRequested: () async {
        if (_change != null) {
          await _flush().timeout(_exitTimeout, onTimeout: () {});
        }
        return AppExitResponse.exit;
      },
    );
    ref.onDispose(() {
      lifecycle.dispose();
      _timer?.cancel();
      _change?.cancel();
    });
    ref.listen(libraryProvider, (before, now) {
      if (now.value case final library?
          when before?.value != null &&
              !identical(before!.value!.history, library.history)) {
        _changed();
      }
    });
    // Без сервера таймери не потрібні.
    ref.listen(accountServerProvider, fireImmediately: true, (_, server) {
      if (server.isLoading) return;
      _timer?.cancel();
      _timer = null;
      if (server.value == null) return;
      _timer = Timer.periodic(_period, (_) {
        if (_visible) unawaited(sync());
      });
      Timer.run(() {
        if (ref.mounted) unawaited(sync());
      });
    });
    return const SharedHistoryState();
  }

  /// На комп'ютері згорнуте вікно грає далі.
  bool get _visible =>
      ref.read(isDesktopProvider) ||
      switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      };

  void _changed() {
    if (_timer == null || _change != null) return;
    final last = _startedAt;
    final wait = last == null
        ? Duration.zero
        : _minPause - DateTime.now().difference(last);
    _change = Timer(wait > _changeDelay ? wait : _changeDelay, _flush);
  }

  Future<void> _flush() {
    _change?.cancel();
    _change = null;
    return sync();
  }

  /// [register] — повідомити серверу про акаунт, навіть якщо історії ще немає.
  ///
  /// Обмін, що вже триває, міг не застати останньої зміни, тож після нього
  /// починається ще один.
  Future<void> sync({bool register = false}) {
    if (_running case final running?) {
      if (register) return running.then((_) => sync(register: true));
      return _next ??= running.then((_) => sync());
    }
    _next = null;
    return _running = _sync(register).whenComplete(() => _running = null);
  }

  Future<void> _sync(bool register) async {
    if (!ref.mounted) return;
    ServerProblem? problem;
    try {
      final server = await ref.read(accountServerProvider.future);
      if (server == null || !ref.mounted) return;
      _startedAt = DateTime.now();
      if (!await _exchange(server, register)) return;
    } on ServerException catch (e) {
      problem = e.problem;
    } on Object catch (e, stack) {
      appLog.add('Спільна історія', e, stack);
      problem = ServerProblem.other;
    }
    if (!ref.mounted) return;
    final removed = problem == ServerProblem.removed;
    state = SharedHistoryState(
      syncedAt: problem == null ? DateTime.now() : state.syncedAt,
      problem: removed ? null : problem,
      detached: removed || state.detached,
    );
    if (problem == ServerProblem.unreachable) _refreshAddress();
    if (removed) {
      // Далі пристрій має власну історію, окрему від решти.
      await ref.read(accountProvider.notifier).replace(Account.create());
    }
  }

  void _refreshAddress() {
    final now = DateTime.now();
    if (_addressAt case final last? when now.difference(last) < _addressPause) {
      return;
    }
    _addressAt = now;
    ref.invalidate(serverUrlProvider);
  }

  /// false — надсилати ще нічого: порожні акаунти серверу ні до чого.
  Future<bool> _exchange(AccountServer server, bool register) async {
    final store = ref.read(libraryStoreProvider);
    final account = await ref.read(accountProvider.future);
    var changed = false;
    // Двічі — коли сервер утратив дані.
    for (var i = 0; i < 2; i++) {
      if (!ref.mounted) return false;
      final request = await store.historyChanges();
      if (!register &&
          (request['entries']! as List).isEmpty &&
          !await store.sharesHistory()) {
        return false;
      }
      if (!ref.mounted) return false;
      final name = _named == account
          ? ''
          : await ref.read(deviceNameProvider.future);
      final response = await server.sync(request, name: name);
      // Тим часом пристрій могли приєднати до іншого акаунта.
      if (!ref.mounted || ref.read(accountProvider).value != account) {
        return false;
      }
      _named = account;
      final merged = await store.mergeHistory(request, response);
      changed |= merged.changed;
      if (!merged.again) break;
    }
    if (changed && ref.mounted) {
      await ref.read(libraryProvider.notifier).reload();
    }
    return true;
  }

  /// Приєднує пристрій до акаунта з ключем [secret].
  Future<void> join(List<int> secret) async {
    final old = await ref.read(accountServerProvider.future);
    final account = await ref.read(accountProvider.future);
    await ref.read(accountProvider.notifier).replace(Account.create(secret));
    if (ref.mounted) state = const SharedHistoryState();
    // Старий акаунт без пристроїв серверу зберігати нема чого.
    try {
      await old?.remove(account.device);
    } on ServerException {
      // Без цього теж працює.
    }
    if (ref.mounted) await sync(register: true);
  }
}

/// Пристрої акаунта; перший — цей.
final devicesProvider = FutureProvider.autoDispose<List<AccountDevice>>((
  ref,
) async {
  final server = await ref.watch(accountServerProvider.future);
  return server == null ? const [] : server.devices();
}, retry: (_, _) => null);
