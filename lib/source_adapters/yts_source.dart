import 'dart:convert';

import 'package:dio/dio.dart';

import '../search/models.dart';
import '../torrent/torrent_data.dart';
import '../sources/release_source.dart';
import '../sources/source_http.dart';

final _hash = RegExp(r'^[a-fA-F0-9]{40}$');
final _slug = RegExp(r'^[a-zA-Z0-9_-]+$');

/// Публічний API з документації YTS. На пристрої достатньо infohash
/// для відтворення, зокрема після відновлення роздачі з кешу.
class YtsSource implements TorrentSource, PartialSource, OptionalSource, SearchPolicy {
  @override
  bool get supportsImdb => true;
  @override
  String get cacheKey => id;

  YtsSource(this._dio);

  final Dio _dio;
  static const _limit = 50;

  @override
  String get id => 'yts';
  @override
  String get displayName => 'YTS';
  @override
  Duration get timeout => const Duration(seconds: 20);

  @override
  bool mayHave({required TitleKind kind, required int year}) =>
      kind == TitleKind.film;

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    final title = query.title.trim();
    if (title.isEmpty) return const SourcePage([]);
    final page = int.tryParse(cursor ?? '') ?? 1;
    final url = Uri.https('movies-api.accel.li', '/api/v2/list_movies.json', {
      'query_term': title,
      'page': '$page',
      'limit': '$_limit',
    });
    final response = await sourceRequest(_dio, url, cancel: cancel);
    ensureSuccess(response);
    return parseYts(responseText(response), page: page,
        imdb: RegExp(r'^tt\d{7,10}$').hasMatch(title) ? title : null);
  }

  @override
  Future<TorrentData> loadTorrent(
    Release release, {
    required CancelSignal cancel,
  }) async {
    if (cancel.isCancelled || !_hash.hasMatch(release.id)) {
      throw const SourceException(SourceStatus.failed);
    }
    return MagnetData(Uri.parse('magnet:?xt=urn:btih:${release.id}'
        '&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce'
        '&tr=udp%3A%2F%2Ftracker.openbittorrent.com%3A80'));
  }
}

int? _number(Object? value) => int.tryParse('$value');

SourcePage parseYts(String body, {int page = 1, String? imdb}) {
  const invalid = SourceException(SourceStatus.parseError);
  final Object? root;
  try {
    root = jsonDecode(body);
  } on FormatException {
    throw invalid;
  }
  if (root is! Map || root['status'] != 'ok') throw invalid;
  final data = root['data'];
  if (data is! Map) throw invalid;
  final count = _number(data['movie_count']);
  if (count == 0) return const SourcePage([]);
  final movies = data['movies'];
  if (movies is! List || count == null) throw invalid;
  final items = <String, Release>{};
  for (final movie in movies.whereType<Map>()) {
    if (imdb != null && movie['imdb_code'] != imdb) continue;
    final title = movie['title'];
    final year = _number(movie['year']);
    final slug = movie['slug'];
    final torrents = movie['torrents'];
    if (title is! String || title.trim().isEmpty || year == null ||
        slug is! String || !_slug.hasMatch(slug) || torrents is! List) {
      continue;
    }
    for (final file in torrents.whereType<Map>()) {
      final hash = file['hash'];
      if (hash is! String || !_hash.hasMatch(hash)) continue;
      final id = hash.toLowerCase();
      final details = [
        file['quality'], file['type'], file['video_codec'], movie['language'],
      ].whereType<String>().join(' ');
      final timestamp = _number(file['date_uploaded_unix']);
      items[id] = Release(
        id: id,
        source: 'yts',
        title: '$title ($year) $details'.trim(),
        sourceUrl: Uri.https('yts.proxyninja.org', '/movies/$slug'),
        year: year,
        kind: TitleKind.film,
        quality: switch (file['quality']) {
          '720p' => Quality.hd720,
          '1080p' => Quality.fullHd1080,
          '2160p' || '4K' => Quality.uhd4k,
          '480p' => Quality.sd,
          _ => null,
        },
        sizeBytes: _number(file['size_bytes']),
        seeders: _number(file['seeds']),
        addedOn: timestamp != null && timestamp > 0 && timestamp < 4102444800
            ? DateTime.fromMillisecondsSinceEpoch(timestamp * 1000, isUtc: true)
            : null,
      );
    }
  }
  if (items.isEmpty && movies.isNotEmpty) throw invalid;
  final limit = _number(data['limit']) ?? YtsSource._limit;
  return SourcePage(
    items.values.toList(),
    nextCursor: limit > 0 && page * limit < count ? '${page + 1}' : null,
  );
}
