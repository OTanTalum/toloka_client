import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../search/models.dart';
import '../search/page_cache.dart';
import '../search/search_service.dart';
import '../search/title_group.dart';
import '../sources/release_source.dart';
import '../sources/tmdb.dart';
import '../sync/account.dart';
import '../torrent/own_torrents.dart';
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

/// Перебіг обміну із сервером. [createdAt] — коли там створено акаунт,
/// [sentAt] — коли тутешні записи востаннє
/// надіслано, [clearedAt] — коли історію востаннє очищено; у секундах Unix.
typedef _SharedState = ({
  int createdAt,
  int revision,
  int sentAt,
  int clearedAt,
});

/// Обране, історія та кеш на пристрої.
class LibraryStore implements PageCache {
  const LibraryStore(this._db);

  static const historyLimit = 100;
  static const _queryLimit = 10;
  static const _viewer = 'viewer-name';

  /// Дані TMDB не можна зберігати довше пів року.
  static const _artworkAge = Duration(days: 90);
  static const _retryArtworkAge = Duration(days: 3);

  static const _availabilityPrefix = 'available:';
  static const _availableAge = Duration(days: 14);
  static const _missingAge = Duration(days: 3);
  static const _unsureAge = Duration(days: 1);
  static const _pagePrefix = 'page:';

  /// Давній фільм навряд чи з'явиться на трекерах за кілька днів.
  static const _oldMissingAge = Duration(days: 14);

  static const _subtitles = 'subtitles';
  static const _waiting = 'waiting';
  static const _videoLimit = 'video-limit';
  static const _delayPrefix = 'subtitle-delay:';

  /// Є після першого обміну історією із сервером.
  static const _shared = 'account-history';
  static const _account = 'account';
  static const _catalogIds = 'catalog-ids';
  static const _serverUrl = 'server-url';
  static const _awards = 'awards';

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
    await _clearDelays();
    if (await _sharedState() case final state?) {
      await _saveShared((
        createdAt: state.createdAt,
        revision: state.revision,
        sentAt: state.sentAt,
        clearedAt: _seconds(DateTime.now()),
      ));
    }
  });

  Future<void> _clearDelays() => (_db.delete(
    _db.preferences,
  )..where((t) => t.id.like('$_delayPrefix%'))).go();

  /// Номери власних торентів людини, які є в історії.
  Future<Set<String>> ownTorrents() async {
    final rows = await (_db.select(
      _db.watchPositions,
    )..where((t) => t.source.equals(ownTorrentSource))).get();
    return {for (final row in rows) row.releaseId};
  }

  /// Що надіслати серверу: усе змінене з минулого обміну. Власні торенти
  /// лишаються тут: на іншому пристрої немає файлу, з якого їх відкрито.
  Future<Map<String, Object?>> historyChanges() => _db.transaction(() async {
    final now = DateTime.now();
    final state = await _sharedState();
    final sentAt = state?.sentAt ?? 0;
    // Годинник могли перевести назад, тоді надсилається все.
    final since = sentAt > _seconds(now) ? 0 : sentAt;
    await _fixFuture(_seconds(now), max(since, state?.clearedAt ?? 0));
    final rows =
        await (_db.select(_db.watchPositions)
              ..where(
                (t) =>
                    t.watchedAt.isBiggerOrEqualValue(
                      DateTime.fromMillisecondsSinceEpoch(since * 1000),
                    ) &
                    t.source.equals(ownTorrentSource).not(),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.watchedAt)])
              ..limit(historyLimit))
            .get();
    return {
      'now': _seconds(now),
      'createdAt': state?.createdAt ?? 0,
      'since': state?.revision ?? 0,
      'clearedAt': state?.clearedAt ?? 0,
      'entries': [
        for (final row in rows)
          {
            'source': row.source,
            'releaseId': row.releaseId,
            'fileName': row.fileName,
            'data': row.data,
            'positionMs': row.positionMs,
            'durationMs': row.durationMs,
            'watchedAt': _seconds(row.watchedAt),
          },
      ],
    };
  });

  /// Повертає в минуле записи, зроблені, коли годинник поспішав. Інакше вони
  /// перемагали б усе новіше на всіх пристроях, доки не настане їхній час.
  ///
  /// Коли саме їх зроблено, невідомо, тож вони стають найстарішими з ще не
  /// надісланих і поступаються тому, що дивилися на інших пристроях.
  Future<void> _fixFuture(int now, int last) {
    DateTime at(int seconds) =>
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    return (_db.update(
      _db.watchPositions,
    )..where((t) => t.watchedAt.isBiggerThanValue(at(now)))).write(
      WatchPositionsCompanion(
        watchedAt: Value(at(last == 0 ? now : min(now, last + 1))),
      ),
    );
  }

  /// Чи був уже обмін історією із сервером.
  Future<bool> sharesHistory() async => await _sharedState() != null;

  /// Додає відповідь сервера на [request]. again — сервер утратив попередні
  /// дані, тож треба ще один обмін, з усією історією.
  Future<({bool changed, bool again})> mergeHistory(
    Map<String, Object?> request,
    Map<String, Object?> response,
  ) => _db.transaction(() async {
    // Поки тривав обмін, історію могли очистити тут.
    final state = await _sharedState();
    final here = state?.clearedAt ?? 0;
    final there = response['clearedAt']! as int;
    final clearedAt = max(here, there);
    var changed = false;
    // Нове підключення не видаляє того, що пристрій зібрав раніше.
    if (state != null && there > here) {
      final deleted =
          await (_db.delete(_db.watchPositions)..where(
                (t) => t.watchedAt.isSmallerOrEqualValue(
                  DateTime.fromMillisecondsSinceEpoch(there * 1000),
                ),
              ))
              .go();
      await _clearDelays();
      changed = deleted > 0;
    }
    for (final item in response['entries']! as List) {
      final entry = (item as Map).cast<String, Object?>();
      final row = WatchPosition(
        source: entry['source']! as String,
        releaseId: entry['releaseId']! as String,
        fileName: entry['fileName']! as String,
        data: entry['data']! as String,
        positionMs: entry['positionMs']! as int,
        durationMs: entry['durationMs']! as int,
        watchedAt: DateTime.fromMillisecondsSinceEpoch(
          (entry['watchedAt']! as int) * 1000,
        ),
      );
      if (_seconds(row.watchedAt) <= clearedAt) continue;
      final saved =
          await (_db.select(_db.watchPositions)..where(
                (t) =>
                    t.source.equals(row.source) &
                    t.releaseId.equals(row.releaseId) &
                    t.fileName.equals(row.fileName),
              ))
              .getSingleOrNull();
      if (saved != null && !row.watchedAt.isAfter(saved.watchedAt)) continue;
      await _db.into(_db.watchPositions).insertOnConflictUpdate(row);
      changed = true;
    }
    final createdAt = response['createdAt']! as int;
    final again = state != null && state.createdAt != createdAt;
    await _saveShared((
      createdAt: createdAt,
      revision: response['revision']! as int,
      sentAt: again ? 0 : request['now']! as int,
      clearedAt: clearedAt,
    ));
    return (changed: changed, again: again);
  });

  /// null — акаунта ще немає. Ключ лежить поруч з історією, яку захищає на
  /// сервері: тут вона й так не зашифрована.
  Future<Account?> account() async =>
      Account.fromJson(await _preference(_account));

  /// Зберігає акаунт. Обмін з ним почнеться спочатку, а історія лишиться.
  Future<void> saveAccount(Account account) => _db.transaction(() async {
    await _savePreference(_account, account.toJson());
    await (_db.delete(
      _db.preferences,
    )..where((t) => t.id.equals(_shared))).go();
  });

  /// Остання відома адреса сервера.
  Future<String?> serverUrl() async => await _preference(_serverUrl) as String?;

  Future<void> saveServerUrl(String url) => _savePreference(_serverUrl, url);

  /// Завантажений список кінонагород і коли про нього питали.
  Future<({String body, DateTime checkedAt})?> awards() async =>
      switch (await _preference(_awards)) {
        {'body': final String body, 'at': final int at} => (
          body: body,
          checkedAt: DateTime.fromMillisecondsSinceEpoch(at),
        ),
        _ => null,
      };

  Future<void> saveAwards(String body, DateTime checkedAt) => _savePreference(
    _awards,
    {'body': body, 'at': checkedAt.millisecondsSinceEpoch},
  );

  Future<_SharedState?> _sharedState() async {
    final json = await _preference(_shared);
    return json is Map
        ? (
            createdAt: json['createdAt'] as int,
            revision: json['revision'] as int,
            sentAt: json['sentAt'] as int,
            clearedAt: json['clearedAt'] as int,
          )
        : null;
  }

  Future<void> _saveShared(_SharedState state) => _savePreference(_shared, {
    'createdAt': state.createdAt,
    'revision': state.revision,
    'sentAt': state.sentAt,
    'clearedAt': state.clearedAt,
  });

  /// База й сервер зберігають час із точністю до секунди.
  static int _seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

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

  /// Ім'я для спільного перегляду; null — людина його ще не міняла.
  Future<String?> viewerName() async => await _preference(_viewer) as String?;

  Future<void> saveViewerName(String name) => _savePreference(_viewer, name);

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

  /// Номери в TMDB для новинок головної, за [TitleGroup.key].
  /// null — TMDB такого не знає.
  Future<Map<String, String?>> catalogIds() async =>
      switch (await _preference(_catalogIds)) {
        final Map<String, Object?> saved => {
          for (final MapEntry(:key, :value) in saved.entries)
            if (value is String?) key: value,
        },
        _ => {},
      };

  Future<void> saveCatalogIds(Map<String, String?> ids) =>
      _savePreference(_catalogIds, ids);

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

  /// Серед першої сторінки фільму не було, а решту сторінок не дивилися.
  Future<void> saveUnsure(TmdbTitle title) => cacheList(_unsureId(title), []);

  Future<bool> isUnsure(TmdbTitle title) async {
    final saved = await cachedList(_unsureId(title));
    return saved != null &&
        DateTime.now().difference(saved.fetchedAt) < _unsureAge;
  }

  Future<void> forgetAvailability(TmdbTitle title) => (_db.delete(
    _db.cachedLists,
  )..where((t) => t.id.isIn([_availabilityId(title), _unsureId(title)]))).go();

  static String _unsureId(TmdbTitle title) =>
      '${_availabilityPrefix}unsure:${title.kind.name}:${title.id}';

  @override
  Future<SavedPage?> load(PageKey key) async {
    final row = await (_db.select(
      _db.cachedLists,
    )..where((t) => t.id.equals(_pageId(key)))).getSingleOrNull();
    if (row == null) return null;
    try {
      return (
        page: pageFromJson((jsonDecode(row.data) as Map).cast()),
        loadedAt: row.fetchedAt,
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  Future<void> save(PageKey key, SourcePage page) => _db
      .into(_db.cachedLists)
      .insertOnConflictUpdate(
        CachedListsCompanion.insert(
          id: _pageId(key),
          data: jsonEncode(pageToJson(page)),
          fetchedAt: DateTime.now(),
        ),
      );

  @override
  Future<void> forget(String title) {
    final prefix = _pagesOf(title);
    return (_db.delete(
      _db.cachedLists,
    )..where((t) => t.id.substr(1, prefix.length).equals(prefix))).go();
  }

  /// Назва у JSON, тож не змішається з рештою ключа.
  static String _pagesOf(String title) => '$_pagePrefix${jsonEncode(title)}:';

  static String _pageId(PageKey key) =>
      '${_pagesOf(key.title)}${key.source}:'
      '${key.addedFrom?.toIso8601String() ?? ''}:${key.cursor ?? ''}';

  /// Скільки байтів може зайняти відео; null — людина не вибирала.
  Future<int?> videoLimit() async => await _preference(_videoLimit) as int?;

  Future<void> saveVideoLimit(int bytes) => _savePreference(_videoLimit, bytes);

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
    await (_db.delete(_db.cachedLists)..where(
          (t) =>
              t.id.like('$_pagePrefix%') &
              t.fetchedAt.isSmallerThanValue(
                now.subtract(SearchService.cacheAge),
              ),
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
