import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/title_group.dart';
import '../../sources/release_source.dart';
import '../../sources/tmdb.dart';
import '../library/library_state.dart';
import '../providers.dart';

typedef HistoryPicks = ({
  /// Переглянуте, за яким підібрано, від останнього.
  List<TmdbTitle> watched,
  List<TmdbTitle> titles,
  bool hasMore,
  bool failed,
});

/// Схоже на переглянуте: що TMDB радить до останніх фільмів з історії.
/// Без історії або ключа TMDB порожньо.
final historyPicksProvider =
    AsyncNotifierProvider.autoDispose<HistoryPicksNotifier, HistoryPicks>(
      HistoryPicksNotifier.new,
      retry: retryCatalog,
    );

class HistoryPicksNotifier extends AsyncNotifier<HistoryPicks> {
  /// За скількома останніми фільмами підбирати. Кожен — два-три запити.
  static const _seeds = 8;

  /// Увімкнене на хвилину ще нічого не каже про смак.
  static const _minProgress = 0.05;

  static const HistoryPicks _nothing = (
    watched: [],
    titles: [],
    hasMore: false,
    failed: false,
  );

  late CancelSignal _cancel;
  var _watched = <TmdbTitle>[];

  /// Ключі всього переглянутого: вдруге його не радимо.
  var _known = <String>{};

  /// Наступна сторінка порад до фільму з [_watched] за його місцем.
  /// Немає запису — поради скінчилися.
  final _pages = <int, int>{};
  bool _loading = false;

  @override
  FutureOr<HistoryPicks> build() {
    _cancel = CancelSignal();
    ref.onDispose(_cancel.cancel);
    _watched = [];
    _pages.clear();
    _loading = false;
    final tmdb = ref.watch(tmdbProvider);
    // Плеєр зберігає місце кожні кілька секунд, а добірка залежить лише
    // від того, які фільми є в історії.
    ref.watch(
      libraryProvider.select(
        (library) => [
          for (final group in _seedsOf(library.value)) group.key,
          '',
          for (final entry in library.value?.titles ?? const [])
            entry.group.key,
        ].join('\n'),
      ),
    );
    final library = ref.read(libraryProvider).value;
    final groups = _seedsOf(library);
    if (tmdb == null || groups.isEmpty) return _nothing;
    _known = {for (final entry in library!.history) ...entry.group.keys};
    return _start(tmdb, groups, _cancel);
  }

  static List<TitleGroup> _seedsOf(LibraryState? library) {
    final seeds = <TitleGroup>[];
    for (final entry in library?.history ?? const []) {
      if (seeds.length == _seeds) break;
      if (entry.progress < _minProgress) continue;
      if (!seeds.any(entry.group.isSameTitle)) seeds.add(entry.group);
    }
    return seeds;
  }

  Future<HistoryPicks> _start(
    Tmdb tmdb,
    List<TitleGroup> groups,
    CancelSignal cancel,
  ) async {
    SourceException? failure;
    final found = await Future.wait([
      for (final group in groups)
        () async {
          try {
            return await tmdb.findTitle(group, cancel: cancel);
          } on SourceException catch (e) {
            failure = e;
            return null;
          }
        }(),
    ]);
    if (cancel.isCancelled) return _nothing;
    final seen = <CatalogRequest>{};
    _watched = [
      for (final title in found.nonNulls)
        if (seen.add(CatalogRequest(title))) title,
    ];
    for (var i = 0; i < _watched.length; i++) {
      _pages[i] = 1;
    }
    final first = await _load(tmdb, const [], cancel);
    failure ??= first.failure;
    if (first.titles.isEmpty && failure != null) throw failure!;
    return (
      watched: _watched,
      titles: first.titles,
      hasMore: _pages.isNotEmpty,
      failed: false,
    );
  }

  /// Збій лишає вже завантажене, повторний виклик пробує ті самі сторінки.
  Future<void> loadMore() async {
    final current = state.value;
    final tmdb = ref.read(tmdbProvider);
    if (_loading || tmdb == null || current == null || !current.hasMore) return;
    _loading = true;
    final cancel = _cancel;
    final next = await _load(tmdb, current.titles, cancel);
    // Історія тим часом могла змінитися, і добірка почалася спочатку.
    if (cancel.isCancelled) return;
    _loading = false;
    state = AsyncData((
      watched: current.watched,
      titles: [...current.titles, ...next.titles],
      hasMore: _pages.isNotEmpty,
      failed: next.titles.isEmpty && next.failure != null,
    ));
  }

  /// Наступні сторінки порад, доки не знайдеться хоч щось нове.
  Future<({List<TmdbTitle> titles, SourceException? failure})> _load(
    Tmdb tmdb,
    List<TmdbTitle> shown,
    CancelSignal cancel,
  ) async {
    final skip = {
      for (final t in shown.followedBy(_watched)) CatalogRequest(t),
    };
    while (_pages.isNotEmpty && !cancel.isCancelled) {
      SourceException? failure;
      var answered = false;
      final lists = <int, List<TmdbTitle>>{};
      await Future.wait([
        for (final MapEntry(key: seed, value: page) in {..._pages}.entries)
          () async {
            try {
              final (:titles, :hasMore) = await tmdb.similarTitles(
                _watched[seed],
                page: page,
                cancel: cancel,
              );
              if (cancel.isCancelled) return;
              answered = true;
              lists[seed] = titles;
              hasMore ? _pages[seed] = page + 1 : _pages.remove(seed);
            } on SourceException catch (e) {
              failure = e;
            }
          }(),
      ]);
      final titles = rankPicks([
        for (var seed = 0; seed < _watched.length; seed++)
          [
            for (final title in lists[seed] ?? const <TmdbTitle>[])
              // Без постера плитка нічого не каже про незнайомий фільм.
              if (title.artwork.poster != null &&
                  !skip.contains(CatalogRequest(title)) &&
                  !_isKnown(title))
                title,
          ],
      ]);
      if (titles.isNotEmpty || !answered) {
        return (titles: titles, failure: failure);
      }
    }
    return (titles: const <TmdbTitle>[], failure: null);
  }

  bool _isKnown(TmdbTitle title) => TitleGroup.unreleased(
    names: title.names.toList(),
    year: title.year,
    kind: title.kind,
  ).keys.any(_known.contains);
}

/// Зводить поради до кількох фільмів в один список. [lists] — від останнього
/// переглянутого. Вище стоїть те, що радять до кількох фільмів одразу,
/// до нещодавніших і ближче до початку списку.
List<TmdbTitle> rankPicks(List<List<TmdbTitle>> lists) {
  final found = <CatalogRequest, TmdbTitle>{};
  final scores = <CatalogRequest, double>{};
  for (final (age, list) in lists.indexed) {
    for (final (place, title) in list.indexed) {
      final key = CatalogRequest(title);
      found.putIfAbsent(key, () => title);
      scores[key] =
          (scores[key] ?? 0) + 1 / (1 + 0.15 * age) / (1 + 0.1 * place);
    }
  }
  // Сортування Dart не зберігає порядку рівних.
  final order = {for (final (i, key) in found.keys.indexed) key: i};
  final keys = found.keys.toList()
    ..sort((a, b) {
      final byScore = scores[b]!.compareTo(scores[a]!);
      return byScore != 0 ? byScore : order[a]!.compareTo(order[b]!);
    });
  return [for (final key in keys) found[key]!];
}
