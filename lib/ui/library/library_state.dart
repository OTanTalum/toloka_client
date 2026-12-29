import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../log.dart';
import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../storage/library_store.dart';
import '../providers.dart';

class LibraryState {
  const LibraryState({
    this.favorites = const [],
    this.history = const [],
    this.queries = const [],
  });

  /// Як збережено: сезони серіалу могли додати окремо.
  final List<TitleGroup> favorites;

  /// Обране без повторів того самого серіалу.
  List<TitleGroup> get favoriteTitles {
    final seen = <TitleGroup>[];
    for (final group in favorites) {
      if (!seen.any(group.isSameTitle)) seen.add(group);
    }
    return seen;
  }

  /// Усі відеофайли, від останнього переглянутого.
  final List<WatchEntry> history;
  final List<String> queries;

  bool isFavorite(TitleGroup group) => favorites.any(group.isSameTitle);

  /// Останній файл кожного фільму.
  List<WatchEntry> get titles {
    final seen = <WatchEntry>[];
    for (final entry in history) {
      if (!seen.any((e) => e.group.isSameTitle(entry.group))) seen.add(entry);
    }
    return seen;
  }

  List<WatchEntry> get unfinished => [
    for (final entry in titles)
      if (!entry.isFinished) entry,
  ];

  WatchEntry? resumeFor(TitleGroup group) =>
      unfinished.where((e) => e.group.isSameTitle(group)).firstOrNull;

  /// [entry] стає останнім переглянутим і замінює запис того самого файлу.
  LibraryState withEntry(WatchEntry entry) => LibraryState(
    favorites: favorites,
    history: [
      entry,
      for (final e in history)
        if (!e.isSameFile(entry)) e,
    ].take(LibraryStore.historyLimit).toList(),
    queries: queries,
  );

  /// Де зупинився перегляд саме цього файлу.
  Duration? positionOf(Release release, String fileName) => history
      .where(
        (e) =>
            e.release.source == release.source &&
            e.release.id == release.id &&
            e.fileName == fileName &&
            !e.isFinished,
      )
      .firstOrNull
      ?.position;
}

final libraryProvider = AsyncNotifierProvider<LibraryNotifier, LibraryState>(
  LibraryNotifier.new,
);

class LibraryNotifier extends AsyncNotifier<LibraryState> {
  LibraryStore get _store => ref.read(libraryStoreProvider);

  @override
  Future<LibraryState> build() async {
    final store = ref.watch(libraryStoreProvider);
    return LibraryState(
      favorites: await store.favorites(),
      history: await store.history(),
      queries: await store.recentQueries(),
    );
  }

  Future<void> toggleFavorite(TitleGroup group) => _change((state) async {
    final saved = state.favorites.where(group.isSameTitle).toList();
    if (saved.isEmpty) return _store.addFavorite(group);
    for (final item in saved) {
      await _store.removeFavorite(item);
    }
  });

  /// Плеєр зберігає місце кожні кілька секунд, тож решта історії
  /// не перечитується: з кожним фільмом це тривало б довше.
  Future<void> saveEntry(WatchEntry entry) async {
    await _store.saveEntry(entry);
    if (!ref.mounted) return;
    // Якщо бібліотека саме перечитується, вона могла не застати цього запису.
    final current = await future;
    if (!ref.mounted) return;
    state = AsyncData(current.withEntry(entry));
  }

  /// Історію змінив обмін з іншими пристроями.
  Future<void> reload() => _change((_) async {});

  Future<void> clearHistory() => _change((_) async {
    await _store.clearHistory();
    try {
      await ref.read(ownTorrentsProvider).clear();
    } catch (e) {
      appLog.add('Власний торент', e);
    }
  });

  Future<void> saveQuery(String query) =>
      _change((_) => _store.saveQuery(query));

  Future<void> clearQueries() => _change((_) => _store.clearQueries());

  Future<void> _change(Future<void> Function(LibraryState) action) async {
    await action(await future);
    if (!ref.mounted) return;
    ref.invalidateSelf();
    await future;
  }
}
