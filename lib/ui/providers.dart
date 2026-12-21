import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../search/models.dart';
import '../search/search_service.dart';
import '../sources/demo_source.dart';
import '../sources/release_source.dart';
import '../sources/site_client.dart';
import '../sources/toloka_source.dart';
import '../sources/utp_source.dart';
import '../storage/credentials.dart';
import '../storage/cookie_session.dart';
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
  final cancel = CancelSignal();
  ref.onDispose(cancel.cancel);
  return source.findPreview(release, cancel: cancel);
}, retry: (_, _) => null);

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
