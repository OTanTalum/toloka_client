import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../log.dart';
import '../../sync/history_server.dart';
import '../common/device.dart';
import '../providers.dart';
import 'library_state.dart';

class SharedHistoryState {
  const SharedHistoryState({this.access, this.syncedAt, this.problem});

  /// null — пристрій не підключено.
  final ServerAccess? access;
  final DateTime? syncedAt;

  /// Чому не вдався останній обмін.
  final ServerProblem? problem;
}

final sharedHistoryProvider =
    AsyncNotifierProvider<SharedHistoryNotifier, SharedHistoryState>(
      SharedHistoryNotifier.new,
      retry: (_, _) => null,
    );

/// Обмінюється історією із сервером: після запуску й повернення в застосунок,
/// невдовзі після кожної зміни та щохвилини, щоб побачити чужі.
class SharedHistoryNotifier extends AsyncNotifier<SharedHistoryState> {
  static const _period = Duration(minutes: 1);

  /// Плеєр зберігає місце кожні 10 секунд, надсилати можна рідше.
  static const _minPause = Duration(seconds: 15);
  static const _changeDelay = Duration(seconds: 2);
  static const _exitTimeout = Duration(seconds: 2);

  Timer? _timer;
  Timer? _change;
  DateTime? _startedAt;
  Future<void>? _running;
  Future<void>? _next;

  @override
  Future<SharedHistoryState> build() async {
    final store = ref.watch(historyAccessStoreProvider);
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
      _stop();
    });
    ref.listen(libraryProvider, (before, now) {
      // Обране й запити не передаються.
      if (now.value case final library?
          when before?.value != null &&
              !identical(before!.value!.history, library.history)) {
        _changed();
      }
    });
    final ServerAccess? access;
    try {
      access = ServerAccess.fromJson(await store.read());
    } on Object catch (e) {
      appLog.add('Спільна історія', e);
      return const SharedHistoryState();
    }
    if (access != null && ref.mounted) _start();
    return SharedHistoryState(access: access);
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(_period, (_) {
      if (_visible) unawaited(sync());
    });
    // Стан з'явиться лише після build.
    Timer.run(() {
      if (ref.mounted) unawaited(sync());
    });
  }

  void _stop() {
    _timer?.cancel();
    _change?.cancel();
    _timer = _change = null;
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

  /// Підключає пристрій. null — вдалося.
  Future<ServerProblem?> connect(ServerAccess access) async {
    await disconnect();
    try {
      await _exchange(access);
    } on ServerException catch (e) {
      return e.problem;
    }
    await ref.read(historyAccessStoreProvider).write(access.toJson());
    if (!ref.mounted) return null;
    state = AsyncData(
      SharedHistoryState(access: access, syncedAt: DateTime.now()),
    );
    _start();
    return null;
  }

  Future<void> disconnect() async {
    await future;
    _stop();
    await (_next ?? _running);
    await ref.read(historyAccessStoreProvider).write(null);
    await ref.read(libraryStoreProvider).forgetHistoryServer();
    if (ref.mounted) state = const AsyncData(SharedHistoryState());
  }

  /// Обмін, що вже триває, міг не застати останньої зміни, тож після нього
  /// починається ще один.
  Future<void> sync() {
    if (_running case final running?) {
      return _next ??= running.then((_) => sync());
    }
    _next = null;
    return _running = _sync().whenComplete(() => _running = null);
  }

  Future<void> _sync() async {
    final access = state.value?.access;
    if (access == null) return;
    _startedAt = DateTime.now();
    ServerProblem? problem;
    try {
      await _exchange(access);
    } on ServerException catch (e) {
      problem = e.problem;
    } on Object catch (e, stack) {
      appLog.add('Спільна історія', e, stack);
      problem = ServerProblem.other;
    }
    if (!ref.mounted) return;
    state = AsyncData(
      SharedHistoryState(
        access: access,
        syncedAt: problem == null ? DateTime.now() : state.value?.syncedAt,
        problem: problem,
      ),
    );
  }

  Future<void> _exchange(ServerAccess access) async {
    final store = ref.read(libraryStoreProvider);
    final server = ref.read(historyServerProvider);
    final request = await store.historyChanges();
    final response = await server.sync(access, request);
    final changed = await store.mergeHistory(request, response);
    if (changed && ref.mounted) {
      await ref.read(libraryProvider.notifier).reload();
    }
  }
}
