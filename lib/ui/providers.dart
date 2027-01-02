import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show PlatformException, rootBundle;
import 'package:flutter/widgets.dart' show ImageProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../search/detail_search.dart';
import '../search/known_searches.dart';
import '../sources/title_metadata.dart';
import '../search/models.dart';
import '../search/search_service.dart';
import '../search/sorting.dart';
import '../search/title_group.dart';
import '../sources/artwork_finder.dart';
import '../sources/availability.dart';
import '../sources/catalog.dart';
import '../sources/installed_module.dart';
import '../sources/icon_filter.dart';
import '../sources/imdb_ratings.dart';
import '../sources/release_source.dart';
import '../sources/awards.dart';
import '../sources/tmdb.dart';
import '../storage/credentials.dart';
import '../storage/database.dart';
import '../storage/library_store.dart';
import '../sync/account.dart';
import '../sync/server_address.dart';
import '../sync/server_client.dart';
import '../torrent/own_torrents.dart';
import '../torrent/torrent_data.dart';
import '../torrent/torrent_files.dart';
import '../torrent/torrent_player.dart';
import '../update/updater.dart';
import 'common/wide_image.dart';

final dioProvider = Provider<Dio>(
  (ref) => Dio(BaseOptions(connectTimeout: const Duration(seconds: 10))),
);
final torrentPlayerProvider = Provider((ref) => const TorrentPlayer());

/// Замінюється в тестах, де немає libmpv.
final playerFactoryProvider = Provider<Player Function(PlayerConfiguration)>(
  (ref) =>
      (configuration) => Player(configuration: configuration),
);

final externalSourcesProvider = Provider<List<ReleaseSource>>(
  (ref) => installedModule.optional(ref, ref.watch(dioProvider)),
);

final sourcesProvider = Provider<List<ReleaseSource>>(
  (ref) => [
    ...installedModule.primary(ref, ref.watch(dioProvider)),
    ...ref.watch(externalSourcesProvider),
  ],
);

final knownSearchesProvider = Provider((_) => KnownSearches());

final searchServiceProvider = Provider(
  (ref) => SearchService(
    ref.watch(sourcesProvider),
    pages: ref.watch(libraryStoreProvider),
    known: ref.watch(knownSearchesProvider),
  ),
);

final databaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
});

final libraryStoreProvider = Provider(
  (ref) => LibraryStore(ref.watch(databaseProvider)),
);

/// Адреса сервера; null — його немає, і все, що від нього залежить, сховано.
///
/// Береться з файла в репозиторії, без зв'язку — остання відома. Доки файл
/// порожній, діє адреса, яку людина ввела в застосунку 1.11.
final serverUrlProvider = FutureProvider<Uri?>((ref) async {
  const fixed = String.fromEnvironment('SERVER_URL');
  if (fixed.isNotEmpty) return ServerAddress.parse(fixed);
  final store = ref.watch(libraryStoreProvider);
  final fetched = await ServerAddress(ref.watch(dioProvider)).fetch();
  if (fetched != null) await store.saveServerUrl(fetched);
  return ServerAddress.parse(fetched ?? await store.serverUrl()) ??
      await _enteredServer();
}, retry: (_, _) => null);

Future<Uri?> _enteredServer() async {
  try {
    final saved = await const SecureTokenStore('history_server').read();
    return switch (jsonDecode(saved ?? 'null')) {
      {'url': final String url} => ServerAddress.parse(url),
      _ => null,
    };
  } on PlatformException {
    return null;
  } on FormatException {
    return null;
  }
}

final accountProvider = AsyncNotifierProvider<AccountNotifier, Account>(
  AccountNotifier.new,
);

/// Анонімний акаунт цього пристрою. Перший створюється сам.
class AccountNotifier extends AsyncNotifier<Account> {
  @override
  Future<Account> build() async {
    final store = ref.watch(libraryStoreProvider);
    if (await store.account() case final account?) return account;
    final account = Account.create();
    await store.saveAccount(account);
    return account;
  }

  /// Переходить на інший акаунт. Історія пристрою додасться до нього.
  Future<void> replace(Account account) async {
    await future;
    await ref.read(libraryStoreProvider).saveAccount(account);
    if (ref.mounted) state = AsyncData(account);
  }
}

/// Запити до сервера від імені акаунта; null — сервера немає.
final serverClientProvider = FutureProvider<ServerClient?>((ref) async {
  final url = await ref.watch(serverUrlProvider.future);
  if (url == null || !ref.mounted) return null;
  final account = await ref.watch(accountProvider.future);
  return ServerClient(ref.watch(dioProvider), url, account);
}, retry: (_, _) => null);

/// Усі роздачі фільму. Збережене й новинки знають лише частину з них.
final titleReleasesProvider = StreamProvider.autoDispose
    .family<TitleGroup, TitleGroup>(
      (ref, group) => ref
          .watch(searchServiceProvider)
          .search(SearchQuery(title: group.name), reuse: true)
          .map(
            // Свіжі дані стоять останніми й замінюють збережені.
            (result) =>
                groupReleases([...group.releases, ...result.releases])
                    .firstWhere(group.isSameTitle),
          ),
      retry: (_, _) => null,
    );

/// Каталог TMDB. null — застосунок зібрано без ключа, тоді зображення беруться
/// лише зі сторінок роздач.
final tmdbProvider = Provider<Tmdb?>((ref) {
  final key = const String.fromEnvironment('TMDB_API_KEY').trim();
  return key.isEmpty ? null : Tmdb(ref.watch(dioProvider), key);
});

/// null — для цього пристрою оновлень у релізах немає.
final updaterProvider = Provider<Updater?>(
  (ref) => switch (updateAsset) {
    final asset? => Updater(ref.watch(dioProvider), asset),
    null => null,
  },
);

final appVersionProvider = FutureProvider(
  (ref) async => (await PackageInfo.fromPlatform()).version,
  retry: (_, _) => null,
);

final artworkFinderProvider = Provider(
  (ref) => ArtworkFinder(ref.watch(libraryStoreProvider), {
    for (final s in ref.watch(sourcesProvider).whereType<ArtworkSource>())
      s.id: s,
  }, ref.watch(tmdbProvider)),
);

/// Під час пошуку групи створюються заново, тому порівнюються ключі.
class ArtworkRequest {
  const ArtworkRequest(this.group, {this.wide = false});

  final TitleGroup group;
  final bool wide;

  @override
  bool operator ==(Object other) =>
      other is ArtworkRequest &&
      other.group.key == group.key &&
      other.wide == wide;

  @override
  int get hashCode => Object.hash(group.key, wide);
}

/// Зображення фільму. Шукає, доки плитка на екрані; після збою пробує ще.
final artworkProvider = FutureProvider.autoDispose
    .family<Artwork, ArtworkRequest>(
      (ref, request) async {
        final cancel = CancelSignal();
        ref.onDispose(cancel.cancel);
        final found = await ref
            .watch(artworkFinderProvider)
            .find(request.group, wide: request.wide, cancel: cancel);
        if (ref.mounted) ref.keepAlive();
        return found;
      },
      // Довше за паузу черги, інакше повтор одразу отримає відмову.
      retry: (count, _) => count < 3 ? Duration(seconds: 70 << count) : null,
    );

/// Широке зображення, уже завантажене й справді горизонтальне: скріншотом
/// в описі може виявитися і вертикальна картинка чи значок. Тоді його заміняє
/// перший справжній скріншот.
final wideImageProvider = FutureProvider.autoDispose.family<Uri?, TitleGroup>((
  ref,
  group,
) async {
  final request = artworkProvider(ArtworkRequest(group, wide: true));
  final url = (await ref.watch(request.future)).wide;
  if (url == null || !ref.mounted) return null;
  final load = ref.watch(imageLoaderProvider);
  if (await isWideImage(load(url))) return url;
  if (!ref.mounted) return null;
  final frames = await ref.watch(screenshotsProvider(group).future);
  final frame = frames.firstOrNull?.full;
  if (frame == null || frame == url) return null;
  return await isWideImage(load(frame)) ? frame : null;
}, retry: (_, _) => null);

/// Блоки сторінки фільму зникають мовчки, тож після збою вона питає ще:
/// невдовзі, а якщо TMDB відмовив — коли мине пауза черги.
Duration? _retryCatalog(int count, Object error) {
  if (count >= 3 || error is! SourceException) return null;
  return switch (error.status) {
    SourceStatus.offline ||
    SourceStatus.timeout ||
    SourceStatus.failed => Duration(seconds: 3 << count),
    SourceStatus.rateLimited ||
    SourceStatus.blocked => Duration(seconds: 70 << count),
    _ => null,
  };
}

/// Опис і жанри. null — ще шукаємо, немає в каталозі або немає ключа.
final detailsProvider = FutureProvider.autoDispose
    .family<TmdbDetails?, TitleGroup>((ref, group) async {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return await ref.watch(tmdbProvider)?.findDetails(group, cancel: cancel);
    }, retry: _retryCatalog);

final castProvider = FutureProvider.autoDispose
    .family<List<TmdbPerson>, TitleGroup>((ref, group) async {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return await ref.watch(tmdbProvider)?.findCast(group, cancel: cancel) ??
          const [];
    }, retry: _retryCatalog);

final crewProvider = FutureProvider.autoDispose
    .family<List<TmdbPerson>, TitleGroup>((ref, group) async {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return await ref.watch(tmdbProvider)?.findCrew(group, cancel: cancel) ??
          const [];
    }, retry: _retryCatalog);

final recommendationsProvider = FutureProvider.autoDispose
    .family<List<TmdbTitle>, TitleGroup>((ref, group) async {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return await ref
              .watch(tmdbProvider)
              ?.findRecommendations(group, cancel: cancel) ??
          const [];
    }, retry: _retryCatalog);

/// Початок добірки TMDB для ряду головної. Без ключа TMDB порожньо.
final catalogRailProvider = FutureProvider.autoDispose
    .family<List<TmdbTitle>, CatalogQuery>((ref, query) async {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      final page = await ref
          .watch(tmdbProvider)
          ?.discover(query, cancel: cancel);
      return [
        // Без постера плитка нічого не каже про незнайомий фільм.
        for (final title in page?.titles ?? const <TmdbTitle>[])
          if (title.artwork.poster != null) title,
      ];
    }, retry: _retryCatalog);

/// Учасників конкурсів немає в API TMDB, тож вони мають окремий список.
final awardsProvider = FutureProvider<AwardsTable>(
  (ref) => AwardsFile(
    ref.watch(dioProvider),
    ref.watch(libraryStoreProvider),
    bundled: () => rootBundle.loadString('assets/awards.json'),
  ).load(),
  retry: (_, _) => null,
);

final awardTitlesProvider = StreamProvider.autoDispose
    .family<List<AwardTitle>, AwardEdition>((ref, edition) async* {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      final tmdb = ref.watch(tmdbProvider);
      final table = await ref.watch(awardsProvider.future);
      if (tmdb == null) {
        yield const [];
      } else {
        yield* loadAwardTitles(table.entries(edition), tmdb, cancel: cancel);
      }
    }, retry: (_, _) => null);

final filmographyProvider = FutureProvider.autoDispose
    .family<List<TmdbRole>, ({int id, bool crew})>((ref, person) async {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return await ref
              .watch(tmdbProvider)
              ?.filmography(person.id, crew: person.crew, cancel: cancel) ??
          const [];
    }, retry: (_, _) => null);

/// Під час пошуку групи створюються заново, тому порівнюються ключі.
class FactsRequest {
  const FactsRequest(this.group, {required this.keywords});

  final TitleGroup group;

  /// Ключові слова коштують окремого запиту.
  final bool keywords;

  @override
  bool operator ==(Object other) =>
      other is FactsRequest &&
      other.group.key == group.key &&
      other.keywords == keywords;

  @override
  int get hashCode => Object.hash(group.key, keywords);
}

/// null — TMDB не впізнав фільму.
final catalogFactsProvider = FutureProvider.autoDispose
    .family<CatalogFacts?, FactsRequest>((ref, request) async {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return await ref
          .watch(tmdbProvider)
          ?.findFacts(
            request.group,
            keywords: request.keywords,
            cancel: cancel,
          );
    }, retry: (_, _) => null);

/// Фільми й серіали каталогу за назвою.
final catalogSearchProvider = StreamProvider.autoDispose
    .family<List<TmdbTitle>, String>((ref, query) {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return ref.watch(tmdbProvider)?.searchTitles(query, cancel: cancel) ??
          Stream.value(const []);
    }, retry: (_, _) => null);

/// Ключові слова фільму з каталогу.
final titleKeywordsProvider = FutureProvider.autoDispose
    .family<Set<int>, CatalogRequest>((ref, request) async {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return await ref
              .watch(tmdbProvider)
              ?.titleKeywords(request.title, cancel: cancel) ??
          const {};
    }, retry: (_, _) => null);

/// [imdb] заповнено, лише коли за цими оцінками й упорядковано.
typedef CatalogList = ({
  List<TmdbTitle> titles,
  Map<CatalogRequest, double> imdb,
  bool hasMore,
  bool failed,
});

typedef _CatalogPart = ({
  List<TmdbTitle> titles,
  Map<CatalogRequest, double> imdb,
  bool hasMore,
  int page,
});

/// Добірка з каталогу TMDB, яка довантажується сторінками.
final catalogProvider = AsyncNotifierProvider.autoDispose
    .family<CatalogNotifier, CatalogList, CatalogQuery>(
      CatalogNotifier.new,
      retry: (_, _) => null,
    );

class CatalogNotifier extends AsyncNotifier<CatalogList> {
  CatalogNotifier(this.query);

  final CatalogQuery query;
  late CancelSignal _cancel;
  int _page = 1;
  bool _loading = false;

  @override
  Future<CatalogList> build() async {
    _cancel = CancelSignal();
    ref.onDispose(_cancel.cancel);
    final first = await _load(1);
    _page = first.page;
    return (
      titles: first.titles,
      imdb: first.imdb,
      hasMore: first.hasMore,
      failed: false,
    );
  }

  /// Збій лишає вже завантажене, повторний виклик пробує ту саму сторінку.
  Future<void> loadMore() async {
    final current = state.value;
    if (_loading || current == null || !current.hasMore) return;
    _loading = true;
    try {
      final next = await _load(_page + 1);
      if (!ref.mounted) return;
      _page = next.page;
      // Поки гортали, список міг зсунутися й повторити фільм.
      final seen = {for (final t in current.titles) t.id};
      state = AsyncData((
        titles: [
          ...current.titles,
          for (final t in next.titles)
            if (seen.add(t.id)) t,
        ],
        imdb: {...current.imdb, ...next.imdb},
        hasMore: next.hasMore,
        failed: false,
      ));
    } on SourceException {
      if (!ref.mounted) return;
      state = AsyncData((
        titles: current.titles,
        imdb: current.imdb,
        hasMore: true,
        failed: true,
      ));
    } finally {
      _loading = false;
    }
  }

  /// TMDB не впорядковує за IMDb, тому беремо одразу кілька його сторінок
  /// найкращих і впорядковуємо їх самі. Наступні стають нижче: показане
  /// не має стрибати під час гортання.
  static const _imdbPages = 3;

  /// Повертає й номер останньої завантаженої сторінки.
  Future<_CatalogPart> _load(int page) async {
    final tmdb = ref.read(tmdbProvider);
    if (tmdb == null) {
      return (
        titles: const <TmdbTitle>[],
        imdb: const <CatalogRequest, double>{},
        hasMore: false,
        page: page,
      );
    }
    final rated = query.sort == SortOrder.imdb;
    var last = await tmdb.discover(query, page: page, cancel: _cancel);
    final titles = {for (final t in last.titles) t.id: t};
    if (rated) {
      for (var i = 1; i < _imdbPages && last.hasMore; i++) {
        last = await tmdb.discover(query, page: ++page, cancel: _cancel);
        for (final t in last.titles) {
          titles.putIfAbsent(t.id, () => t);
        }
      }
    }
    final list = titles.values.toList();
    final imdb = rated
        ? await _ratings.findAll(tmdb, list, cancel: _cancel)
        : const <CatalogRequest, double>{};
    return (
      titles: rated
          ? sortByKeys(list, (t) => [imdb[CatalogRequest(t)] ?? -1])
          : list,
      imdb: imdb,
      hasMore: last.hasMore,
      page: page,
    );
  }

  ImdbRatings get _ratings => ref.read(imdbRatingsProvider);
}

final availabilityFinderProvider = Provider(
  (ref) {
    final sources = ref.watch(sourcesProvider);
    return AvailabilityFinder(
      ref.watch(libraryStoreProvider),
      sources.where((s) => s is! OptionalSource).toList(),
      enabledSources: {for (final source in sources) source.id},
      known: ref.watch(knownSearchesProvider),
    );
  },
);

/// Фільм каталогу для знайденої на трекерах групи. null — TMDB його не впізнав.
final catalogTitleProvider = FutureProvider.autoDispose
    .family<TmdbTitle?, ArtworkRequest>((ref, request) async {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return await ref
          .watch(tmdbProvider)
          ?.findTitle(request.group, cancel: cancel);
    }, retry: (_, _) => null);

/// Роздачі фільму з каталогу; null — їх немає. Помилка — невідомо.
/// Перевіряє, лише доки плитка на екрані.
final availabilityProvider = FutureProvider.autoDispose
    .family<TitleGroup?, CatalogRequest>((ref, request) {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return ref
          .watch(availabilityFinderProvider)
          .find(request.title, cancel: cancel);
    }, retry: (_, _) => null);

typedef DetailKey = ({CatalogRequest? catalog, TitleGroup? seed});

DetailKey catalogKey(CatalogRequest request) => (catalog: request, seed: null);

final titleMetadataProvider = FutureProvider.autoDispose
    .family<TitleMetadata, DetailKey>((ref, key) async {
      final tmdb = ref.watch(tmdbProvider);
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      final title = key.catalog?.title ??
          await tmdb?.findTitle(key.seed!, cancel: cancel);
      if (title == null) return const TitleMetadata();
      try {
        if (tmdb != null && !cancel.isCancelled) {
          return TitleMetadata.parse(title, await tmdb.titleMetadata(title, cancel));
        }
      } catch (_) {
        // Недоступність метаданих не блокує пошук за відомою назвою.
      }
      return TitleMetadata.parse(title, const {});
    }, retry: (_, _) => null);

final imdbRatingsProvider = Provider(
  (ref) => ImdbRatings(ref.watch(dioProvider)),
);

final imdbScoreProvider = FutureProvider.autoDispose
    .family<Score?, (String, bool)>((ref, key) {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return ref
          .watch(imdbRatingsProvider)
          .byId(key.$1, series: key.$2, cancel: cancel);
    }, retry: (_, _) => null);

/// Оцінка IMDb фільму з каталогу. null — її немає.
final titleImdbProvider = FutureProvider.autoDispose
    .family<double?, CatalogRequest>((ref, request) async {
      final tmdb = ref.watch(tmdbProvider);
      if (tmdb == null) return null;
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      final score = await ref
          .watch(imdbRatingsProvider)
          .find(tmdb, request.title, cancel: cancel);
      return score?.value;
    }, retry: (_, _) => null);

/// Те саме для знайденого на трекерах. null — і коли TMDB його не впізнав.
final groupImdbProvider = FutureProvider.autoDispose
    .family<double?, ArtworkRequest>((ref, request) async {
      final title = await ref.watch(catalogTitleProvider(request).future);
      if (title == null) return null;
      return ref.watch(titleImdbProvider(CatalogRequest(title)).future);
    }, retry: (_, _) => null);

final detailScanProvider = StreamProvider.autoDispose
    .family<DetailResult, DetailKey>((ref, key) {
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      final sources = ref.watch(sourcesProvider);
      final store = ref.watch(libraryStoreProvider);
      final metadata = ref.watch(titleMetadataProvider(key).future);
      final known = ref.watch(knownSearchesProvider);
      final title = key.catalog?.title;
      final target = key.seed ?? TitleGroup.unreleased(
        names: {title!.title, title.original}.toList(),
        year: title.year,
        kind: title.kind,
      );
      Stream<DetailResult> scan() async* {
        TitleMetadata info;
        try {
          info = await metadata.timeout(const Duration(seconds: 6));
        } catch (_) {
          info = const TitleMetadata();
        }
        if (cancel.isCancelled) return;
        if (title?.year != null && title!.year! > DateTime.now().year) {
          yield (group: null, reports: const <SourceReport>[]);
          return;
        }
        var saved = 0;
        await for (final update in detailSearch(
          target: target, sources: sources, metadata: info, cancel: cancel, known: known,
        )) {
          if (cancel.isCancelled) return;
          final group = update.group;
          // Не запускаємо ще одну фонову перевірку плитки під час повтору.
          // Порожню відповідь зберігаємо лише після повної перевірки.
          if (title != null && group == null && update.reports.isNotEmpty &&
              update.reports.every((s) => s.status == SourceStatus.empty && !s.hasMore) &&
              sources.any((s) => s is! PartialSource)) {
            try {
              await store.saveAvailability(title, const []);
              if (ref.mounted) ref.invalidate(availabilityProvider(key.catalog!));
            } catch (_) {
              // Помилка збереження не змінює відповідь джерел.
            }
          }
          if (title != null && group != null && group.releases.length > saved &&
              (saved == 0 || update.reports.every((s) => s.status != SourceStatus.pending))) {
            final id = 'tmdb:${title.kind.name}:${title.id}';
            try {
              await store.saveAvailability(title, [
                for (final r in group.releases) r.withTitleId(id),
              ]);
              saved = group.releases.length;
              if (ref.mounted) ref.invalidate(availabilityProvider(key.catalog!));
            } catch (_) {
              // Навіть якщо кеш недоступний, результат має з'явитися одразу.
            }
          }
          yield update;
        }
      }
      return scan();
    }, retry: (_, _) => null);

final detailAvailabilityProvider = Provider.autoDispose
    .family<AsyncValue<TitleGroup?>, CatalogRequest>((ref, request) {
      final scan = ref.watch(detailScanProvider(catalogKey(request)));
      if (scan.isLoading) return const AsyncLoading();
      final data = scan.value;
      if (data?.group != null) return AsyncData(data!.group);
      if (scan.hasError) return AsyncError(scan.error!, scan.stackTrace!);
      if (data == null || data.reports.any((s) => s.status == SourceStatus.pending)) {
        return const AsyncLoading();
      }
      for (final report in data.reports) {
        if (report.status.isError || report.hasMore) {
          return AsyncError(SourceException(report.hasMore ? SourceStatus.failed : report.status),
              StackTrace.current);
        }
      }
      return const AsyncData(null);
    });

/// null — дата давня або невідома, тож у кіно фільм уже не йде.
final releaseDatesProvider = FutureProvider.autoDispose
    .family<ReleaseDates?, CatalogRequest>((ref, request) async {
      final title = request.title;
      final released = title.released;
      if (title.kind == TitleKind.series ||
          released == null ||
          DateTime.now().difference(released) > cinemaRun) {
        return null;
      }
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      return await ref.watch(tmdbProvider)?.releaseDates(title, cancel: cancel);
    }, retry: (_, _) => null);

typedef WatchableList = ({List<CatalogMatch> found, bool done});

/// Кілька рекомендацій, які є на трекерах. Перевіряє по одній і зупиняється,
/// щойно їх досить.
final watchableProvider = StreamProvider.autoDispose
    .family<WatchableList, TitleGroup>((ref, group) async* {
      const enough = 5;
      const attempts = 8;
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      final finder = ref.watch(availabilityFinderProvider);
      final titles = await ref.watch(recommendationsProvider(group).future);
      final found = <CatalogMatch>[];
      for (final title in titles.take(attempts)) {
        if (found.length == enough || cancel.isCancelled) break;
        try {
          final match = await finder.find(title, cancel: cancel);
          if (match == null) continue;
          found.add((title: title, group: match));
          yield (found: [...found], done: false);
        } on SourceException {
          // Невідоме не радимо.
        }
      }
      yield (found: found, done: true);
    }, retry: (_, _) => null);

final iconFilterProvider = Provider(
  (ref) => IconFilter(ref.watch(dioProvider)),
);

/// Скріншоти першої з кількох роздач, у якій вони є.
final screenshotsProvider = FutureProvider.autoDispose
    .family<List<Screenshot>, TitleGroup>((ref, group) async {
      const attempts = 3;
      final sources = {
        for (final s
            in ref.watch(sourcesProvider).whereType<ScreenshotSource>())
          s.id: s,
      };
      final icons = ref.watch(iconFilterProvider);
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      final releases = group.releases.where(
        (r) => sources.containsKey(r.source),
      );
      for (final release in releases.take(attempts)) {
        final found = await icons.withoutIcons(
          await sources[release.source]!.findScreenshots(
            release,
            cancel: cancel,
          ),
          cancel: cancel,
        );
        if (found.isNotEmpty || cancel.isCancelled) return found;
      }
      return const [];
    }, retry: (_, _) => null);

/// Зображення з мережі з кешем на диску.
final imageLoaderProvider = Provider<ImageProvider Function(Uri url)>(
  (ref) =>
      (url) => CachedNetworkImageProvider('$url'),
);

/// Видаляє з диска зображення, збережені [imageLoaderProvider].
final imageCacheCleanerProvider = Provider<Future<void> Function()>(
  (ref) => CachedNetworkImageProvider.defaultCacheManager.emptyCache,
);

typedef TorrentLoader = Future<TorrentData> Function(Release release);

final torrentLoaderProvider = Provider<TorrentLoader>((ref) {
  final sources = ref.watch(sourcesProvider);
  final files = ref.watch(torrentFilesProvider);
  final own = ref.watch(ownTorrentsProvider);
  return (release) async {
    if (release.source == ownTorrentSource) {
      return await own.load(release) ??
          (throw const SourceException(SourceStatus.failed));
    }
    if (await files.load(release) case final saved?) return saved;
    final data = await sources
        .whereType<TorrentSource>()
        .firstWhere(
          (s) => s.id == release.source,
          orElse: () => throw const SourceException(SourceStatus.failed),
        )
        .loadTorrent(release, cancel: CancelSignal());
    unawaited(files.save(release, data));
    return data;
  };
});

final torrentFilesProvider = Provider(
  (_) => TorrentFiles(
    () async => Directory(
      '${(await getApplicationCacheDirectory()).path}/torrent-files',
    ),
  ),
);

final ownTorrentsProvider = Provider(
  (_) => OwnTorrents(
    () async => Directory(
      '${(await getApplicationSupportDirectory()).path}/own-torrents',
    ),
  ),
);

/// Скільки байтів може зайняти відео; null — типово для пристрою.
final videoLimitProvider = AsyncNotifierProvider<VideoLimitNotifier, int?>(
  VideoLimitNotifier.new,
);

class VideoLimitNotifier extends AsyncNotifier<int?> {
  @override
  Future<int?> build() => ref.watch(libraryStoreProvider).videoLimit();

  Future<void> select(int bytes) async {
    state = AsyncData(bytes);
    await ref.read(libraryStoreProvider).saveVideoLimit(bytes);
  }
}

/// Повертає false, якщо сторінку не вдалося відкрити.
typedef LinkOpener = Future<bool> Function(Uri uri);

final linkOpenerProvider = Provider<LinkOpener>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);
