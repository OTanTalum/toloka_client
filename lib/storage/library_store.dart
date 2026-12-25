import 'dart:convert';

import 'package:drift/drift.dart';

import '../search/models.dart';
import '../search/title_group.dart';
import '../sources/release_source.dart';
import '../sources/tmdb.dart';
import 'database.dart';
import 'release_json.dart';
import 'subtitle_settings.dart';

/// Незавершений або завершений перегляд одного відеофайлу.
class WatchEntry {
  const WatchEntry({
    required this.group,
    required this.release,
    required this.fileName,
    required this.position,
    required this.duration,
    required this.watchedAt,
  });

  final TitleGroup group;
  final Release release;
  final String fileName;
  final Duration position;
  final Duration duration;
  final DateTime watchedAt;

  double get progress => duration == Duration.zero
      ? 0
      : (position.inMilliseconds / duration.inMilliseconds).clamp(0, 1);

  /// Титри зазвичай ніхто не додивляється.
  bool get isFinished => progress > 0.95;

  bool isSameFile(WatchEntry other) =>
      release.source == other.release.source &&
      release.id == other.release.id &&
      fileName == other.fileName;
}

/// Фільм, появи якого на трекерах чекає людина.
class WaitingEntry {
  const WaitingEntry({
    required this.title,
    required this.checkedAt,
    this.releases = const [],
  });

  final TmdbTitle title;

  /// Коли трекери востаннє питали саме про нього.
  final DateTime checkedAt;

  /// Порожньо, доки фільм не з'явився.
  final List<Release> releases;

  TitleGroup? get group => groupReleases(releases).firstOrNull;
}

/// Обране, історія та кеш на пристрої.
class LibraryStore {
  const LibraryStore(this._db);

  static const historyLimit = 100;
  static const _queryLimit = 10;

  /// Дані TMDB не можна зберігати довше пів року.
  static const _artworkAge = Duration(days: 90);
  static const _retryArtworkAge = Duration(days: 3);

  static const _availabilityPrefix = 'available:';
  static const _availableAge = Duration(days: 14);
  static const _missingAge = Duration(days: 3);

  /// Давній фільм навряд чи з'явиться на трекерах за кілька днів.
  static const _oldMissingAge = Duration(days: 14);

  static const _subtitles = 'subtitles';
  static const _waiting = 'waiting';
  static const _delayPrefix = 'subtitle-delay:';

  final AppDatabase _db;

  Future<List<TitleGroup>> favorites() async {
    final rows = await (_db.select(
      _db.favorites,
    )..orderBy([(t) => OrderingTerm.desc(t.addedAt)])).get();
    return [for (final row in rows) ?_decodeGroup(row.data)];
  }

  Future<void> addFavorite(TitleGroup group) => _db
      .into(_db.favorites)
      .insertOnConflictUpdate(
        FavoritesCompanion.insert(
          key: group.key,
          data: _encode(group.releases),
          addedAt: DateTime.now(),
        ),
      );

  Future<void> removeFavorite(TitleGroup group) =>
      (_db.delete(_db.favorites)..where((t) => t.key.isIn(group.keys))).go();

  /// Від останнього переглянутого.
  Future<List<WatchEntry>> history() async {
    final rows =
        await (_db.select(_db.watchPositions)
              ..orderBy([(t) => OrderingTerm.desc(t.watchedAt)])
              ..limit(historyLimit))
            .get();
    return [for (final row in rows) ?_decodeEntry(row)];
  }

  Future<void> saveEntry(WatchEntry entry) => _db
      .into(_db.watchPositions)
      .insertOnConflictUpdate(
        WatchPositionsCompanion.insert(
          source: entry.release.source,
          releaseId: entry.release.id,
          fileName: entry.fileName,
          data: _encode(entry.group.releases),
          positionMs: entry.position.inMilliseconds,
          durationMs: entry.duration.inMilliseconds,
          watchedAt: entry.watchedAt,
        ),
      );

  /// Затримки субтитрів теж зберігають назви переглянутих файлів.
  Future<void> clearHistory() => _db.transaction(() async {
    await _db.delete(_db.watchPositions).go();
    await (_db.delete(
      _db.preferences,
    )..where((t) => t.id.like('$_delayPrefix%'))).go();
  });

  Future<List<WaitingEntry>> waiting() async {
    final json = await _preference(_waiting);
    if (json is! List) return const [];
    return [
      for (final item in json.cast<Map<String, Object?>>())
        if (tmdbTitleFromJson(item['title']! as Map<String, Object?>)
            case final title?)
          WaitingEntry(
            title: title,
            checkedAt: DateTime.parse(item['checkedAt']! as String),
            releases: [
              for (final release in item['releases']! as List)
                releaseFromJson(release as Map<String, Object?>),
            ],
          ),
    ];
  }

  Future<void> saveWaiting(List<WaitingEntry> entries) =>
      _savePreference(_waiting, [
        for (final entry in entries)
          {
            'title': tmdbTitleToJson(entry.title),
            'checkedAt': entry.checkedAt.toIso8601String(),
            'releases': [...entry.releases.map(releaseToJson)],
          },
      ]);

  Future<SubtitleSettings> subtitleSettings() async {
    final json = await _preference(_subtitles);
    return json is Map
        ? SubtitleSettings.fromJson(json.cast())
        : const SubtitleSettings();
  }

  Future<void> saveSubtitleSettings(SubtitleSettings settings) =>
      _savePreference(_subtitles, settings.toJson());

  /// Затримка виправляє розбіжність одного файлу, тому на інші не діє.
  Future<Duration> subtitleDelay(Release release, String fileName) async {
    final ms = await _preference(_delayId(release, fileName));
    return ms is int ? Duration(milliseconds: ms) : Duration.zero;
  }

  Future<void> saveSubtitleDelay(
    Release release,
    String fileName,
    Duration delay,
  ) async {
    final id = _delayId(release, fileName);
    if (delay != Duration.zero) {
      return _savePreference(id, delay.inMilliseconds);
    }
    await (_db.delete(_db.preferences)..where((t) => t.id.equals(id))).go();
  }

  static String _delayId(Release release, String fileName) =>
      '$_delayPrefix${release.source}/${release.id}/$fileName';

  Future<Object?> _preference(String id) async {
    final row = await (_db.select(
      _db.preferences,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : jsonDecode(row.data);
  }

  Future<void> _savePreference(String id, Object data) => _db
      .into(_db.preferences)
      .insertOnConflictUpdate(
        PreferencesCompanion.insert(id: id, data: jsonEncode(data)),
      );

  Future<List<String>> recentQueries() async {
    final rows =
        await (_db.select(_db.recentQueries)
              ..orderBy([(t) => OrderingTerm.desc(t.usedAt)])
              ..limit(_queryLimit))
            .get();
    return [for (final row in rows) row.query];
  }

  Future<void> saveQuery(String query) => _db
      .into(_db.recentQueries)
      .insertOnConflictUpdate(
        RecentQueriesCompanion.insert(query: query, usedAt: DateTime.now()),
      );

  Future<void> clearQueries() => _db.delete(_db.recentQueries).go();

  Future<({List<Release> releases, DateTime fetchedAt})?> cachedList(
    String id,
  ) async {
    final row = await (_db.select(
      _db.cachedLists,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null
        ? null
        : (releases: _decode(row.data), fetchedAt: row.fetchedAt);
  }

  Future<void> cacheList(String id, List<Release> releases) => _db
      .into(_db.cachedLists)
      .insertOnConflictUpdate(
        CachedListsCompanion.insert(
          id: id,
          data: _encode(releases),
          fetchedAt: DateTime.now(),
        ),
      );

  /// Роздачі фільму з каталогу, порожній список — їх немає.
  /// null — ще не перевіряли або час перевірити знову.
  Future<List<Release>?> availability(TmdbTitle title) async {
    final saved = await cachedList(_availabilityId(title));
    if (saved == null) return null;
    final age = DateTime.now().difference(saved.fetchedAt);
    final old = (title.year ?? DateTime.now().year) < DateTime.now().year - 1;
    final limit = saved.releases.isNotEmpty
        ? _availableAge
        : old
        ? _oldMissingAge
        : _missingAge;
    return age > limit ? null : saved.releases;
  }

  Future<void> saveAvailability(TmdbTitle title, List<Release> releases) =>
      cacheList(_availabilityId(title), releases);

  Future<void> forgetAvailability(TmdbTitle title) => (_db.delete(
    _db.cachedLists,
  )..where((t) => t.id.equals(_availabilityId(title)))).go();

  /// Після підключення джерела відсутнє могло з'явитися.
  Future<void> clearAvailability() => (_db.delete(
    _db.cachedLists,
  )..where((t) => t.id.like('$_availabilityPrefix%'))).go();

  static String _availabilityId(TmdbTitle title) =>
      '$_availabilityPrefix${title.kind.name}:${title.id}';

  /// Новинки, наявність роздач і адреси зображень: усе це можна отримати знову.
  Future<void> clearCache() => _db.transaction(() async {
    await _db.delete(_db.cachedLists).go();
    await _db.delete(_db.artworks).go();
  });

  /// Прибирає те, чого застосунок уже не прочитає.
  Future<void> prune() => _db.transaction(() async {
    final now = DateTime.now();
    await (_db.delete(_db.artworks)..where(
          (t) => t.checkedAt.isSmallerThanValue(now.subtract(_artworkAge)),
        ))
        .go();
    await (_db.delete(_db.cachedLists)..where(
          (t) =>
              t.id.like('$_availabilityPrefix%') &
              t.fetchedAt.isSmallerThanValue(now.subtract(_availableAge)),
        ))
        .go();
    final oldest =
        await (_db.select(_db.watchPositions)
              ..orderBy([(t) => OrderingTerm.desc(t.watchedAt)])
              ..limit(1, offset: historyLimit - 1))
            .getSingleOrNull();
    if (oldest != null) {
      await (_db.delete(
        _db.watchPositions,
      )..where((t) => t.watchedAt.isSmallerThanValue(oldest.watchedAt))).go();
    }
  });

  /// null — ще не шукали або час пошукати знову.
  Future<Artwork?> artwork(TitleGroup group, {required bool tmdb}) async {
    final rows =
        await (_db.select(_db.artworks)
              ..where((t) => t.key.isIn(group.keys))
              ..orderBy([(t) => OrderingTerm.desc(t.checkedAt)])
              ..limit(1))
            .get();
    final row = rows.firstOrNull;
    if (row == null) return null;
    final complete = row.poster != null && row.wide != null;
    if (!complete && tmdb && !row.tmdb) return null;
    final age = DateTime.now().difference(row.checkedAt);
    if (age > (complete ? _artworkAge : _retryArtworkAge)) return null;
    Uri? uri(String? value) => value == null ? null : Uri.tryParse(value);
    return (poster: uri(row.poster), wide: uri(row.wide));
  }

  Future<void> saveArtwork(
    TitleGroup group,
    Artwork artwork, {
    required bool tmdb,
  }) => _db
      .into(_db.artworks)
      .insertOnConflictUpdate(
        ArtworksCompanion.insert(
          key: group.key,
          poster: Value(artwork.poster?.toString()),
          wide: Value(artwork.wide?.toString()),
          tmdb: tmdb,
          checkedAt: DateTime.now(),
        ),
      );

  static String _encode(List<Release> releases) =>
      jsonEncode([for (final r in releases) releaseToJson(r)]);

  /// Запис, який не вдалося прочитати, пропускається, а не ламає екран.
  static List<Release> _decode(String data) {
    try {
      return [
        for (final item in jsonDecode(data) as List)
          releaseFromJson((item as Map).cast()),
      ];
    } on FormatException {
      return const [];
    } on TypeError {
      return const [];
    }
  }

  static TitleGroup? _decodeGroup(String data) =>
      groupReleases(_decode(data)).firstOrNull;

  static WatchEntry? _decodeEntry(WatchPosition row) {
    final group = _decodeGroup(row.data);
    final release = group?.releases
        .where((r) => r.source == row.source && r.id == row.releaseId)
        .firstOrNull;
    if (group == null || release == null) return null;
    return WatchEntry(
      group: group,
      release: release,
      fileName: row.fileName,
      position: Duration(milliseconds: row.positionMs),
      duration: Duration(milliseconds: row.durationMs),
      watchedAt: row.watchedAt,
    );
  }
}
