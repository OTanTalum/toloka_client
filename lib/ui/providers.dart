import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show ImageProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../search/models.dart';
import '../search/search_service.dart';
import '../search/title_group.dart';
import '../sources/demo_source.dart';
import '../sources/release_source.dart';
import '../sources/site_client.dart';
import '../sources/toloka_source.dart';
import '../sources/utp_source.dart';
import '../storage/credentials.dart';
import '../storage/cookie_session.dart';
import '../storage/database.dart';
import '../storage/library_store.dart';
import '../torrent/torrent_data.dart';
import '../torrent/torrent_player.dart';

/// `--dart-define=DEMO=true` замінює мережеві джерела вигаданими даними.
const _demo = bool.fromEnvironment('DEMO');

final dioProvider = Provider<Dio>(
  (ref) => Dio(BaseOptions(connectTimeout: const Duration(seconds: 10))),
);
final torrentPlayerProvider = Provider((ref) => const TorrentPlayer());

SiteClient _site(Ref ref, Uri base, String storageKey) => SiteClient(
  ref.watch(dioProvider),
  CookieSession(SecureTokenStore(storageKey)),
  base,
);

final sourcesProvider = Provider<List<ReleaseSource>>(
  (ref) => _demo
      ? const [DemoSource()]
      : [
          UtpSource(_site(ref, utpBase, 'utp_cookies')),
          TolokaSource(_site(ref, tolokaBase, 'toloka_cookies')),
        ],
);

final searchServiceProvider = Provider(
  (ref) => SearchService(ref.watch(sourcesProvider)),
);

final databaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
});

final libraryStoreProvider = Provider(
  (ref) => LibraryStore(ref.watch(databaseProvider)),
);

/// Усі роздачі фільму. Збережене й новинки знають лише частину з них.
final titleReleasesProvider = StreamProvider.autoDispose
    .family<TitleGroup, TitleGroup>(
      (ref, group) => ref
          .watch(searchServiceProvider)
          .search(SearchQuery(title: group.name))
          .map(
            // Свіжі дані стоять останніми й замінюють збережені.
            (result) =>
                groupReleases([...group.releases, ...result.releases])
                    .firstWhere(group.isSameTitle),
          ),
      retry: (_, _) => null,
    );

/// Адреса зображення релізу. Живе, доки картка на екрані.
final previewProvider = FutureProvider.autoDispose.family<Uri?, Release>((
  ref,
  release,
) async {
  if (release.previewUrl != null) return release.previewUrl;
  final source = ref
      .watch(sourcesProvider)
      .whereType<PreviewSource>()
      .where((s) => s.id == release.source)
      .firstOrNull;
  if (source == null) return null;
  final store = ref.watch(libraryStoreProvider);
  final saved = await store.poster(release);
  if (saved != null || !ref.mounted) return saved;
  final cancel = CancelSignal();
  ref.onDispose(cancel.cancel);
  final found = await source.findPreview(release, cancel: cancel);
  if (found != null) await store.savePoster(release, found);
  return found;
}, retry: (_, _) => null);

/// Скріншоти першої з кількох роздач, у якій вони є.
final screenshotsProvider = FutureProvider.autoDispose
    .family<List<Screenshot>, TitleGroup>((ref, group) async {
      const attempts = 3;
      final sources = {
        for (final s
            in ref.watch(sourcesProvider).whereType<ScreenshotSource>())
          s.id: s,
      };
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      final releases = group.releases.where(
        (r) => sources.containsKey(r.source),
      );
      for (final release in releases.take(attempts)) {
        final found = await sources[release.source]!.findScreenshots(
          release,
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

typedef TorrentLoader = Future<TorrentData> Function(Release release);

final torrentLoaderProvider = Provider<TorrentLoader>((ref) {
  final sources = ref.watch(sourcesProvider);
  return (release) => sources
      .whereType<TorrentSource>()
      .firstWhere(
        (s) => s.id == release.source,
        orElse: () => throw const SourceException(SourceStatus.failed),
      )
      .loadTorrent(release, cancel: CancelSignal());
});

/// Повертає false, якщо сторінку не вдалося відкрити.
typedef LinkOpener = Future<bool> Function(Uri uri);

final linkOpenerProvider = Provider<LinkOpener>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);
