import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/availability.dart';
import '../../sources/release_source.dart';
import '../../sources/tmdb.dart';
import '../../storage/library_store.dart';
import '../home/home_state.dart';
import '../providers.dart';
import '../title/release_actions.dart';

class WaitingState {
  const WaitingState([this.entries = const []]);

  final List<WaitingEntry> entries;

  /// Уже з'явилися на трекерах.
  List<WaitingEntry> get arrived => [
    for (final e in entries)
      if (e.releases.isNotEmpty) e,
  ];

  List<WaitingEntry> get pending => [
    for (final e in entries)
      if (e.releases.isEmpty) e,
  ];

  bool contains(TmdbTitle title) => entries.any((e) => _same(e.title, title));
}

bool _same(TmdbTitle a, TmdbTitle b) => a.kind == b.kind && a.id == b.id;

/// Фільми, на які чекає людина.
///
/// Спершу звіряє їх із новинками, які головна й так завантажує. Окремо про
/// кожен питає трекери не частіше ніж раз на добу, потроху й лише коли
/// застосунок на екрані.
final waitingProvider = AsyncNotifierProvider<WaitingNotifier, WaitingState>(
  WaitingNotifier.new,
);

class WaitingNotifier extends AsyncNotifier<WaitingState> {
  static const _checkEvery = Duration(hours: 24);
  static const _runEvery = Duration(hours: 1);

  /// Найбільше фільмів за один захід.
  static const _batch = 5;

  LibraryStore get _store => ref.read(libraryStoreProvider);
  final _cancel = CancelSignal();
  Timer? _timer;
  bool _checking = false;

  @override
  Future<WaitingState> build() async {
    ref.onDispose(() {
      _cancel.cancel();
      _timer?.cancel();
    });
    final entries = await ref.watch(libraryStoreProvider).waiting();
    if (!ref.mounted) return WaitingState(entries);
    ref.listen(homeProvider, (_, home) {
      if (home.value case final home?) unawaited(_match(home.latest));
    });
    _schedule(entries, first: true);
    return WaitingState(entries);
  }

  Future<void> toggle(TmdbTitle title) async {
    final current = await future;
    if (current.contains(title)) return remove(title);
    await _save([
      // Щойно перевірено сторінкою фільму.
      WaitingEntry(title: title, checkedAt: DateTime.now()),
      ...current.entries,
    ]);
  }

  Future<void> remove(TmdbTitle title) async => _save([
    for (final e in (await future).entries)
      if (!_same(e.title, title)) e,
  ]);

  Future<void> _save(List<WaitingEntry> entries) async {
    state = AsyncData(WaitingState(entries));
    _schedule(entries);
    await _store.saveWaiting(entries);
  }

  /// Замінює запис, якщо його тим часом не прибрали.
  Future<void> _update(TmdbTitle old, WaitingEntry entry) => _save([
    for (final e in state.requireValue.entries) _same(e.title, old) ? entry : e,
  ]);

  Future<void> _match(List<TitleGroup> latest) async {
    final waiting = (await future).pending;
    if (waiting.isEmpty || !ref.mounted) return;
    final titles = [for (final e in waiting) e.title];
    for (final (:title, :group) in matchCatalog(titles, latest).titles) {
      if (group == null) continue;
      await _store.saveAvailability(title, group.releases);
      if (!ref.mounted) return;
      await _arrive(title, group);
      if (!ref.mounted) return;
    }
  }

  Future<void> _arrive(TmdbTitle title, TitleGroup group) => _update(
    title,
    WaitingEntry(
      title: title,
      checkedAt: DateTime.now(),
      releases: group.releases,
    ),
  );

  void _schedule(List<WaitingEntry> entries, {bool first = false}) {
    if (entries.every((e) => e.releases.isNotEmpty)) {
      _timer?.cancel();
      _timer = null;
    } else if (!(_timer?.isActive ?? false)) {
      // Спершу мають завантажитися новинки.
      _timer = Timer(first ? const Duration(minutes: 1) : _runEvery, _check);
    }
  }

  Future<void> _check() async {
    if (_checking) return;
    _checking = true;
    try {
      final visible = switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      };
      final due = [
        for (final e in state.value?.pending ?? const <WaitingEntry>[])
          if (DateTime.now().difference(e.checkedAt) >= _checkEvery) e,
      ]..sort((a, b) => a.checkedAt.compareTo(b.checkedAt));
      if (visible) {
        for (final entry in due.take(_batch)) {
          if (!await _ask(entry.title)) break;
        }
      }
    } finally {
      _checking = false;
      if (ref.mounted) {
        _timer = null;
        _schedule(state.value?.entries ?? const []);
      }
    }
  }

  /// false — далі питати немає сенсу до наступного разу.
  Future<bool> _ask(TmdbTitle old) async {
    final tmdb = ref.read(tmdbProvider);
    final finder = ref.read(availabilityFinderProvider);
    var title = old;
    try {
      // Дата прем'єри й назва українською могли змінитися.
      title = await tmdb?.refresh(old, cancel: _cancel) ?? old;
    } on SourceException {
      // Досить збереженого.
    }
    try {
      await finder.forget(title);
      final group = await finder.find(title, cancel: _cancel);
      if (!ref.mounted) return false;
      group != null
          ? await _arrive(title, group)
          : await _update(
              old,
              WaitingEntry(title: title, checkedAt: DateTime.now()),
            );
      return ref.mounted;
    } on SourceException catch (e) {
      if (!ref.mounted ||
          e.status == SourceStatus.offline ||
          e.status == SourceStatus.authRequired) {
        return false;
      }
      // Інакше фільм, про який трекер не відповідає, не пускав би решту.
      await _update(old, WaitingEntry(title: title, checkedAt: DateTime.now()));
      return ref.mounted;
    }
  }
}

extension WaitingActions on WidgetRef {
  /// Відкриває фільм, який з'явився, і більше на нього не чекає.
  Future<void> openArrived(WaitingEntry entry) async {
    final group = entry.group;
    if (group == null) return;
    unawaited(read(waitingProvider.notifier).remove(entry.title));
    await openTitle(group, heroTag: 'arrived/${entry.title.id}');
  }
}
