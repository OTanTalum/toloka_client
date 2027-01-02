import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/catalog.dart';
import '../../sources/release_source.dart';
import '../../sources/tmdb.dart';
import '../providers.dart';
import 'history_picks.dart';

/// Трекери мають і книжки, музику та ігри, у них немає якості відео.
bool isVideo(Release release) => release.quality != null;

/// Від найновішої.
int compareByDate(Release a, Release b) =>
    (b.addedOn ?? DateTime(0)).compareTo(a.addedOn ?? DateTime(0));

/// Новинки для рядів головної.
class HomeState {
  const HomeState({
    this.latest = const [],
    this.failures = const [],
    this.loading = false,
  });

  final List<TitleGroup> latest;

  /// Джерела, які не віддали новинок.
  final List<SourceReport> failures;
  final bool loading;
}

final homeProvider = AsyncNotifierProvider<HomeNotifier, HomeState>(
  HomeNotifier.new,
);

class HomeNotifier extends AsyncNotifier<HomeState> {
  static const _cacheId = 'latest';

  /// Постери — окремі запити, тому ряди оновлюються нечасто.
  static const _maxAge = Duration(hours: 3);

  @override
  Future<HomeState> build() async {
    final cached = await ref.watch(libraryStoreProvider).cachedList(_cacheId);
    _ids = await ref.watch(libraryStoreProvider).catalogIds();
    if (!ref.mounted) return const HomeState();
    ref.onDispose(() => _identifying?.cancel());
    final groups = _group(cached?.releases ?? const []);
    final fresh =
        cached != null && DateTime.now().difference(cached.fetchedAt) < _maxAge;
    if (fresh && groups.isNotEmpty) {
      _identify(cached.releases);
      return HomeState(latest: groups);
    }
    if (groups.isEmpty) return _load(groups);
    // Збережене видно одразу, поки вантажаться новинки.
    unawaited(Future(refresh));
    return HomeState(latest: groups, loading: true);
  }

  Future<void> refresh() async {
    if (!ref.mounted) return;
    ref.invalidate(catalogRailProvider);
    ref.invalidate(historyPicksProvider);
    final before = state.value?.latest ?? const <TitleGroup>[];
    state = AsyncData(HomeState(latest: before, loading: true));
    final next = await _load(before);
    if (ref.mounted) state = AsyncData(next);
  }

  Future<HomeState> _load(List<TitleGroup> before) async {
    final store = ref.read(libraryStoreProvider);
    final releases = <Release>[];
    final failures = <SourceReport>[];

    Future<void> load(LatestSource source) async {
      final cancel = CancelSignal();
      var status = SourceStatus.failed;
      try {
        final page = await source
            .latest(cancel: cancel)
            .timeout(source.timeout);
        releases.addAll(page.releases.where(isVideo));
        return;
      } on TimeoutException {
        cancel.cancel();
        status = SourceStatus.timeout;
      } on SourceException catch (e) {
        status = e.status;
      } catch (_) {
        // Збій одного джерела не має ховати новинки інших.
      }
      failures.add(
        SourceReport(
          sourceId: source.id,
          sourceName: source.displayName,
          status: status,
        ),
      );
    }

    await Future.wait(
      ref.read(sourcesProvider).whereType<LatestSource>().map(load),
    );
    if (releases.isEmpty) return HomeState(latest: before, failures: failures);
    releases.sort(compareByDate);
    await store.cacheList(_cacheId, releases);
    if (ref.mounted) _identify(releases);
    return HomeState(latest: _group(releases), failures: failures);
  }

  List<TitleGroup> _group(List<Release> releases) =>
      mergeTitles(groupReleases(releases), (group) => _ids[group.key]);

  /// Номери в TMDB за [TitleGroup.key]; null — фільму там немає.
  Map<String, String?> _ids = {};
  CancelSignal? _identifying;

  /// Той самий фільм на різних сайтах може мати різні назви. Дізнається номери
  /// в TMDB і збирає такі плитки разом. Відповіді зберігаються, тож питає
  /// лише про нові фільми.
  void _identify(List<Release> releases) {
    final tmdb = ref.read(tmdbProvider);
    if (tmdb == null) return;
    _identifying?.cancel();
    final cancel = _identifying = CancelSignal();
    unawaited(_findIds(tmdb, releases, cancel));
  }

  Future<void> _findIds(
    Tmdb tmdb,
    List<Release> releases,
    CancelSignal cancel,
  ) async {
    final groups = groupReleases(releases);
    final ids = {
      for (final group in groups)
        if (_ids.containsKey(group.key)) group.key: _ids[group.key],
    };
    final unknown = [
      for (final group in groups)
        if (!ids.containsKey(group.key) &&
            groups.any((other) => _maySame(group, other)))
          group,
    ];
    if (unknown.isEmpty) return;
    for (final group in unknown) {
      try {
        final title = await tmdb.findTitle(group, cancel: cancel);
        ids[group.key] = title == null
            ? null
            : '${title.kind.name}:${title.id}';
      } on SourceException {
        // Спитаємо наступного разу.
      }
      if (cancel.isCancelled || !ref.mounted) return;
    }
    _ids = ids;
    await ref.read(libraryStoreProvider).saveCatalogIds(ids);
    if (cancel.isCancelled || !ref.mounted) return;
    if (state.value case final current?) {
      state = AsyncData(
        HomeState(
          latest: _group(releases),
          failures: current.failures,
          loading: current.loading,
        ),
      );
    }
  }

  /// Чи варто питати TMDB: тип той самий, а роки близькі.
  static bool _maySame(TitleGroup a, TitleGroup b) {
    if (identical(a, b) || a.kind != b.kind) return false;
    if (a.kind == TitleKind.series) return true;
    final first = a.year;
    final second = b.year;
    return first != null && second != null && (first - second).abs() <= 1;
  }
}

/// Ряди «Популярні …» з новинками одного жанру. Трилерів і жахів серед жанрів
/// серіалів TMDB не має, тож там діє ключове слово.
enum HomeGenre {
  thriller('Популярні трилери', film: 53, seriesKeyword: 316362),
  comedy('Популярні комедії', film: 35, series: 35),
  drama('Популярні драми', film: 18, series: 18),
  horror('Популярні жахи', film: 27, seriesKeyword: 315058),
  fantastic('Популярна фантастика', film: 878, series: 10765);

  const HomeGenre(
    this.title, {
    required this.film,
    this.series,
    this.seriesKeyword,
  });

  final String title;
  final int film;
  final int? series;
  final int? seriesKeyword;

  CatalogQuery query(TitleKind kind) => CatalogQuery(
    kind: kind,
    genres: {?(kind == TitleKind.film ? film : series)},
    keywords: {if (kind == TitleKind.series) ?seriesKeyword},
    recent: true,
    sort: SortOrder.popular,
  );
}

/// Що показує головна: null — і фільми, і серіали.
final homeKindProvider = NotifierProvider<HomeKindNotifier, TitleKind?>(
  HomeKindNotifier.new,
);

class HomeKindNotifier extends Notifier<TitleKind?> {
  @override
  TitleKind? build() => null;

  void select(TitleKind? kind) => state = kind;
}

typedef HomeBannerData = ({TitleGroup group, Uri? wide});

/// Новинка для банера: перша, що має широке зображення, далі перша з постером.
/// Поки триває пошук, на екрані лишається попередня.
final bannerProvider = FutureProvider.autoDispose<HomeBannerData?>((ref) async {
  const candidates = 4;
  const patience = Duration(seconds: 6);
  final kind = ref.watch(homeKindProvider);
  final latest =
      ref.watch(homeProvider.select((home) => home.value?.latest)) ??
      const <TitleGroup>[];
  final groups = latest.where((g) => kind == null || g.kind == kind);
  bool hasPoster(TitleGroup g) => g.previewUrl != null;
  final chosen = [
    ...groups.where(hasPoster),
    ...groups.where((g) => !hasPoster(g)),
  ].take(candidates).toList();
  if (chosen.isEmpty) return null;

  var expired = false;
  final deadline = Completer<void>();
  final timer = Timer(patience, () {
    expired = true;
    deadline.complete();
  });
  ref.onDispose(timer.cancel);

  TitleGroup? withPoster;
  for (final group in chosen) {
    final wide = ref.listen(wideImageProvider(group).future, (_, _) {}).read();
    // Наприкінці очікування лишається те, що вже знайдено.
    final found = await Future.any<Uri?>([
      wide.catchError((Object _) => null),
      deadline.future.then((_) => null),
    ]);
    if (found != null) {
      timer.cancel();
      return (group: group, wide: found);
    }
    if (!ref.mounted) return null;
    final artwork = ref
        .read(artworkProvider(ArtworkRequest(group, wide: true)))
        .value;
    if (hasPoster(group) || artwork?.poster != null) withPoster ??= group;
    if (expired) break;
  }
  timer.cancel();
  return (group: withPoster ?? chosen.first, wide: null);
}, retry: (_, _) => null);
