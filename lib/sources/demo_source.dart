import '../search/matching.dart';
import '../search/models.dart';
import '../search/title_parser.dart';
import '../torrent/torrent_data.dart';
import 'release_source.dart';

/// Локальні вигадані роздачі для розробки екрана без мережі.
class DemoSource implements LatestSource, TorrentSource, LocalSource {
  const DemoSource();

  static const sourceId = 'demo';

  @override
  String get id => sourceId;
  @override
  String get displayName => 'Демо';
  @override
  Duration get timeout => const Duration(seconds: 5);

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async => SourcePage([
    for (final release in demoReleases)
      if (matchesTitle(release, query.title)) release,
  ]);

  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async =>
      SourcePage(demoReleases);

  @override
  Future<TorrentData> loadTorrent(
    Release release, {
    required CancelSignal cancel,
  }) async {
    // Збережені релізи не мають посилання на торент.
    final url = demoReleases
        .where((r) => r.id == release.id)
        .firstOrNull
        ?.torrentUrl;
    if (url == null) throw const SourceException(SourceStatus.parseError);
    return MagnetData(url);
  }
}

/// Вільний фільм Blender Foundation (CC BY), щоб перевіряти P2P-перегляд.
final _sintel = Uri.parse(
  'magnet:?xt=urn:btih:08ada5a7a6183aae1e09d831df6748d566095a10&dn=Sintel'
  '&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337'
  '&tr=udp%3A%2F%2Fexplodie.org%3A6969'
  '&tr=udp%3A%2F%2Ftracker.torrent.eu.org%3A451',
);

Release _demo(
  String id,
  String title, {
  double? gb,
  int? seeders,
  DateTime? addedOn,
  Uri? torrentUrl,
}) => describeRelease(
  id: id,
  source: DemoSource.sourceId,
  title: title,
  sizeBytes: gb == null ? null : (gb * 1e9).round(),
  seeders: seeders,
  addedOn: addedOn,
  torrentUrl: torrentUrl,
  sourceUrl: Uri.https('example.com', '/releases/$id'),
);

final List<Release> demoReleases = [
  _demo(
    'dune-4k',
    'Дюна / Dune (2021) BDRemux 2160p Ukr/Eng',
    gb: 58.4,
    seeders: 41,
    addedOn: DateTime.utc(2026, 12, 15),
  ),
  _demo(
    'dune-1080',
    'Дюна / Dune (2021) BDRip 1080p Ukr/Eng',
    gb: 14.2,
    seeders: 87,
    addedOn: DateTime.utc(2026, 12, 10),
  ),
  _demo(
    'dune-720',
    'Дюна / Dune (2021) WEB-DL 720p Ukr',
    gb: 5.1,
    seeders: 12,
    addedOn: DateTime.utc(2026, 12, 9),
  ),
  _demo(
    'dune-unknown-date',
    'Дюна / Dune (2021) WEB-DL 1080p Ukr',
    gb: 9.8,
    seeders: 5,
  ),
  _demo(
    'dune-1984',
    'Дюна / Dune (1984) DVDRip Ukr',
    gb: 2.1,
    seeders: 3,
    addedOn: DateTime.utc(2024, 3, 2),
  ),
  _demo(
    'dune2-4k',
    'Дюна: Частина друга / Dune: Part Two (2024) 2160p Ukr/Eng',
    gb: 72.6,
    seeders: 64,
    addedOn: DateTime.utc(2026, 11, 28),
  ),
  _demo(
    'blade-runner',
    'Той, що біжить по лезу 2049 / Blade Runner 2049 (2017) 2160p Ukr Dub/Eng',
    gb: 66,
    seeders: 23,
    addedOn: DateTime.utc(2025, 8, 14),
  ),
  _demo(
    'chernobyl-s1',
    'Чорнобиль (Сезон 1) / Chernobyl (Season 1) (2019) 1080p Ukr/Eng',
    gb: 31.5,
    seeders: 38,
    addedOn: DateTime.utc(2026, 4, 26),
  ),
  _demo('sintel', 'Sintel (2010) 720p Sub Eng', torrentUrl: _sintel),
  _demo('minimal', 'Тіні забутих предків'),
];
