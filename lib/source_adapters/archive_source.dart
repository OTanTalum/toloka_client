import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../search/matching.dart';
import '../search/models.dart';
import '../search/title_parser.dart';
import '../torrent/torrent_data.dart';
import '../sources/release_source.dart';
import '../sources/source_http.dart';

final archiveBase = Uri.https('archive.org', '/');

/// Internet Archive: старе кіно, вільне за віком. Вхід не потрібен.
///
/// Самій позначці ліцензії вірити не можна: її ставить той, хто завантажив,
/// і вона буває навіть на нових фільмах студій. Тому беруться лише фільми,
/// старші за строк авторського права у США.
class ArchiveSource implements ArtworkSource, TorrentSource, PartialSource {
  ArchiveSource(this._dio, {this._now = DateTime.now});

  static const sourceId = 'archive';

  /// Фільм, що вийшов у США року N, стає вільним 1 січня року N + 96.
  static const _protectedYears = 96;
  static const _pageSize = 50;

  final Dio _dio;
  final DateTime Function() _now;

  @override
  String get id => sourceId;
  @override
  String get displayName => 'Internet Archive';
  @override
  Duration get timeout => const Duration(seconds: 20);

  int get _lastFreeYear => _now().year - _protectedYears;

  /// На рік більше, бо роки в каталозі й архіві різняться.
  @override
  bool mayHave({required TitleKind kind, required int year}) =>
      kind == TitleKind.film && year <= _lastFreeYear + 1;

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    final filter = archiveQuery(query.title, lastYear: _lastFreeYear);
    if (filter == null) return const SourcePage([]);
    final page = int.tryParse(cursor ?? '') ?? 1;
    final response = await sourceRequest(
      _dio,
      archiveBase.replace(
        path: '/advancedsearch.php',
        queryParameters: {
          'q': filter,
          'fl[]': ['identifier', 'title', 'year', 'publicdate'],
          'sort[]': 'downloads desc',
          'rows': '$_pageSize',
          'page': '$page',
          'output': 'json',
        },
      ),
      cancel: cancel,
    );
    ensureSuccess(response);
    return parseArchiveSearch(
      responseText(response),
      page: page,
      pageSize: _pageSize,
      lastYear: _lastFreeYear,
    );
  }

  /// Мініатюра-кадр: краща за порожню плитку, якщо TMDB фільму не знає.
  @override
  Future<Artwork> findArtwork(
    Release release, {
    required CancelSignal cancel,
  }) async =>
      (poster: archiveBase.resolve('services/img/${release.id}'), wide: null);

  @override
  Future<TorrentData> loadTorrent(
    Release release, {
    required CancelSignal cancel,
  }) async {
    var uri = archiveBase.resolve(
      'download/${release.id}/${release.id}_archive.torrent',
    );
    // Файл лежить на одному з багатьох серверів архіву.
    for (var redirects = 0; redirects < 4; redirects++) {
      final Response<Uint8List> response = await sourceRequest(
        _dio,
        uri,
        cancel: cancel,
      );
      final location = response.headers.value('location');
      final code = response.statusCode ?? 0;
      if (code < 300 || code >= 400 || location == null) {
        ensureSuccess(response);
        return parseTorrent(response);
      }
      uri = uri.resolve(location);
      if (!uri.isScheme('https') ||
          !(uri.host == archiveBase.host ||
              uri.host.endsWith('.${archiveBase.host}'))) {
        break;
      }
    }
    throw const SourceException(SourceStatus.failed);
  }
}

final _yearWord = RegExp(r'^(?:18|19|20)\d\d$');

/// Запит до пошуку архіву; null — шукати нічого.
String? archiveQuery(String title, {required int lastYear}) {
  final words = tokenize(title);
  // Рік у назвах архіву буває не завжди.
  final named = words.where((w) => !_yearWord.hasMatch(w)).toList();
  final wanted = named.isEmpty ? words : named;
  if (wanted.isEmpty) return null;
  return [
    'collection:feature_films',
    'mediatype:movies',
    'format:"Archive BitTorrent"',
    'licenseurl:*publicdomain*',
    'year:[1880 TO $lastYear]',
    // Слова в нижньому регістрі, тож не стануть операторами AND чи NOT.
    'title:(${wanted.join(' AND ')})',
  ].join(' AND ');
}

SourcePage parseArchiveSearch(
  String body, {
  required int page,
  required int pageSize,
  required int lastYear,
}) {
  try {
    final response = (jsonDecode(body) as Map)['response'] as Map;
    final items = (response['docs'] as List).cast<Map<String, Object?>>();
    return SourcePage(
      [for (final item in items) ?_release(item, lastYear)],
      nextCursor: page * pageSize < (response['numFound'] as int)
          ? '${page + 1}'
          : null,
    );
  } on FormatException {
    throw const SourceException(SourceStatus.parseError);
  } on TypeError {
    throw const SourceException(SourceStatus.parseError);
  }
}

final _identifier = RegExp(r'^[A-Za-z0-9._-]+$');

Release? _release(Map<String, Object?> item, int lastYear) {
  final id = item['identifier'];
  final title = _first(item['title']);
  final year = int.tryParse('${_first(item['year'])}');
  if (id is! String ||
      !_identifier.hasMatch(id) ||
      title is! String ||
      year == null ||
      year > lastYear) {
    return null;
  }
  return describeRelease(
    id: id,
    source: ArchiveSource.sourceId,
    title: archiveTitle(title, year),
    sourceUrl: archiveBase.resolve('details/$id'),
    year: year,
    addedOn: DateTime.tryParse('${item['publicdate']}'),
    kind: TitleKind.film,
  );
}

/// Поле, яке архів віддає то значенням, то списком.
Object? _first(Object? value) => value is List ? value.firstOrNull : value;

final _ownedName = RegExp(
  r'''^[\p{L} .]+['’]s\s+["“]([^"“”]+)["”]''',
  unicode: true,
);
final _directedBy = RegExp(r'\s+directed by .*$', caseSensitive: false);
final _brackets = RegExp(r'\(([^()]*)\)');

/// Назва у звичному для трекерів вигляді «Одна / Друга (1925)».
///
/// Архів пише інакше: «Charlie Chaplin's "The Rink"»,
/// «Bronenosets Potyomkin (Battleship Potemkin)», «The_General».
String archiveTitle(String raw, int year) {
  final text = raw.replaceAll('_', ' ').replaceFirst(_directedBy, '').trim();
  final owned = _ownedName.firstMatch(text)?[1];
  final names = {
    if (owned != null)
      owned.trim()
    else ...[
      text.replaceAll(_brackets, ' ').replaceAll(RegExp(r'\s+'), ' ').trim(),
      for (final match in _brackets.allMatches(text))
        // Рік або примітка на зразок «complete & clearer» — не назва.
        if (RegExp(r'^\s*\p{Lu}', unicode: true).hasMatch(match[1]!))
          match[1]!.trim(),
    ],
  }..remove('');
  return '${names.isEmpty ? text : names.join(' / ')} ($year)';
}
