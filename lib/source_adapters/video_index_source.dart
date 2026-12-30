import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:html/parser.dart' as html;

import '../search/models.dart';
import '../search/title_parser.dart';
import '../torrent/torrent_data.dart';
import 'direct_1337x.dart';
import '../sources/release_source.dart';
import '../sources/source_http.dart';

enum VideoIndex {
  one337('1337x', '1337x'),
  nyaa('nyaasi', 'Nyaa'),
  pirateBay('thepiratebay', 'The Pirate Bay'),
  uindex('uindex', 'UIndex'),
  torrentsCsv('torrentscsv', 'Torrents.csv'),
  eztv('eztv', 'EZTV');

  const VideoIndex(this.key, this.label);
  final String key;
  final String label;
}

final _btih = RegExp(r'^[a-fA-F0-9]{40}$');
final _imdb = RegExp(r'^tt(\d{7,10})$');
const _invalid = SourceException(SourceStatus.parseError);

int? _int(Object? value) => int.tryParse('$value');

Map _read(String body) {
  try {
    final data = jsonDecode(body);
    if (data is Map) return data;
  } on FormatException {
    throw _invalid;
  }
  throw _invalid;
}

class VideoIndexSource implements TorrentSource, PartialSource, OptionalSource, SearchPolicy {
  @override
  bool get supportsImdb => index == VideoIndex.eztv;

  VideoIndexSource(this.dio, this.index, {this.adultVideo = false, this.noSeeds = false});

  final bool adultVideo;
  final bool noSeeds;
  @override
  String get cacheKey => switch (index) {
    VideoIndex.pirateBay => '$id:video:$adultVideo:$noSeeds',
    VideoIndex.one337 => '$id:direct-v1',
    _ => id,
  };

  final Dio dio;
  final VideoIndex index;

  @override
  String get id => 'index_${index.key}';
  @override
  String get displayName => index.label;
  @override
  Duration get timeout => const Duration(seconds: 32);

  @override
  bool mayHave({required TitleKind kind, required int year}) =>
      index != VideoIndex.eztv || kind == TitleKind.series;

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    final title = query.title.trim();
    if (title.isEmpty) return const SourcePage([]);
    if (cancel.isCancelled) throw const SourceException(SourceStatus.failed);
    if (index == VideoIndex.uindex || index == VideoIndex.torrentsCsv) {
      final csv = index == VideoIndex.torrentsCsv;
      if (csv && title.runes.length < 3) return const SourcePage([]);
      final url = csv
          ? Uri.https('torrents-csv.com', '/service/search', {
              'q': title, 'size': '100', 'after': ?cursor,
            })
          : Uri.https('uindex.org', '/search.php', {
              'search': title, 'c': '0', 'page': ?cursor,
            });
      final response = await sourceRequest(dio, url, cancel: cancel);
      ensureSuccess(response);
      final body = responseText(response);
      return csv ? _csvPage(body, url, id) : _uindexPage(body, url, id);
    }
    if (index == VideoIndex.eztv) {
      return _episodes(title, cursor, cancel);
    }
    // Числовий курсор — сторінка Knaben. Не змішуємо дві видачі.
    SourceException? directError;
    if (index == VideoIndex.one337 && (cursor == null || cursor.startsWith('page:'))) {
      final page = cursor == null ? 1 : int.tryParse(cursor.substring(5));
      if (page == null) throw _invalid;
      try {
        final direct = await direct1337Search(dio, title, page, cancel);
        if (cursor != null || direct.releases.isNotEmpty || direct.nextCursor != null) {
          return direct;
        }
      } on SourceException catch (error) {
        if (cursor != null || cancel.isCancelled) rethrow;
        directError = error;
      }
      if (cancel.isCancelled) throw const SourceException(SourceStatus.failed);
    }
    final offset = int.tryParse(cursor ?? '') ?? 0;
    final url = Uri.https('api.knaben.org', '/v2/search', {
      'q': title, 't': index.key,
      if (index != VideoIndex.pirateBay) 'c': '2000000,3000000,6000000',
      if (index == VideoIndex.pirateBay && adultVideo) 'xxx': null,
      if (index == VideoIndex.pirateBay && noSeeds) 'dead': null,
      'o': 'seeders', 's': '50', 'f': '$offset',
    });
    final response = await sourceRequest(dio, url, cancel: cancel);
    ensureSuccess(response);
    final result = parseKnaben(responseText(response), index,
        offset: offset, adultVideo: adultVideo);
    if (directError != null && result.releases.isEmpty && result.nextCursor == null) {
      throw directError;
    }
    return result;
  }

  Future<SourcePage> _episodes(
    String title, String? cursor, CancelSignal cancel,
  ) async {
    final parts = cursor?.split(':');
    final page = parts == null ? 1 : int.tryParse(parts.last) ?? 1;
    var imdb = parts?.first ?? title;
    if (!_imdb.hasMatch(imdb)) {
      final url = Uri.https('api.tvmaze.com', '/singlesearch/shows', {'q': title});
      final show = await sourceRequest(dio, url, cancel: cancel);
      if (show.statusCode == 404) return const SourcePage([]);
      ensureSuccess(show);
      final external = _read(responseText(show))['externals'];
      if (external is! Map || external['imdb'] is! String) {
        return const SourcePage([]);
      }
      imdb = external['imdb'] as String;
    }
    final number = _imdb.firstMatch(imdb)?[1];
    if (number == null || page < 1 || page > 100 || cancel.isCancelled) {
      return const SourcePage([]);
    }
    final url = Uri.https('eztvx.to', '/api/get-torrents', {
      'imdb_id': number, 'limit': '100', 'page': '$page',
    });
    final response = await sourceRequest(dio, url, cancel: cancel);
    ensureSuccess(response);
    return parseEpisodes(responseText(response), imdb, page: page);
  }

  @override
  Future<TorrentData> loadTorrent(
    Release release, {required CancelSignal cancel}
  ) async {
    if (cancel.isCancelled) throw const SourceException(SourceStatus.failed);
    final hash = index == VideoIndex.one337 && release.id.startsWith('page:')
        ? await direct1337Hash(dio, release, cancel)
        : release.id;
    if (cancel.isCancelled || !_btih.hasMatch(hash)) {
      throw const SourceException(SourceStatus.failed);
    }
    return MagnetData(Uri.parse('magnet:?xt=urn:btih:$hash'
        '&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce'
        '&tr=udp%3A%2F%2Ftracker.openbittorrent.com%3A80'));
  }
}

String _clean(String title) => title.trim().replaceAll(
  RegExp(r'[._]'), ' ',
).replaceAll(RegExp(r'\s+'), ' ');

/// The Pirate Bay має кліпи й концерти поза розділами кіно й ТБ.
bool videoCategory(String category, String title, {required bool broad}) {
  final label = category.toLowerCase();
  if (RegExp(r'\b(literature|manga|games?|software|applications?|books?|audio only|soundtracks?)\b')
      .hasMatch(label)) {
    return false;
  }
  if (RegExp(r'\b(pictures?|images?|photos?|ebooks?)\b').hasMatch(label)) return false;
  if (RegExp(r'\b(audio|mp3|flac|lossless|music)\b').hasMatch(label) &&
      !RegExp(r'\b(videos?|clips?|concerts?)\b').hasMatch(label) &&
      !RegExp(r'\.(mkv|mp4|avi|webm|mov|m4v|ts|wmv|flv|mpeg|mpg|m2ts|vob|ogv|3gp)$', caseSensitive: false).hasMatch(title)) {
    return false;
  }
  if (broad && RegExp(r'\b(videos?|clips?|concerts?|documentaries|sports|films?|movies|tv|anime|xxx|adult|porn|dvdr|3d|uhd|4k)\b')
      .hasMatch(label)) {
    return true;
  }
  if (label.contains('music') && !broad) return false;
  if (RegExp(r'^(movies|tv|anime)( / |$)').hasMatch(label)) return true;
  if (broad && RegExp(r'\b(1080[pi]|720p|2160p|x26[45]|hevc|web-dl|bdrip|bluray)\b', caseSensitive: false).hasMatch(title)) {
    return true;
  }
  return broad && RegExp(r'\.(mkv|mp4|avi|webm|mov|m4v|ts|wmv|flv|mpeg|mpg|m2ts|vob|ogv|3gp)$', caseSensitive: false)
      .hasMatch(title);
}

SourcePage parseKnaben(String body, VideoIndex index, {int offset = 0, bool adultVideo = false}) {
  final data = _read(body);
  final hits = data['hits'];
  if (hits is! List) throw _invalid;
  final releases = <String, Release>{};
  for (final item in hits.whereType<Map>()) {
    final title = item['title'];
    final hash = item['hash'];
    final category = item['category'] ?? '';
    if (category is String && RegExp(r'\b(xxx|adult|porn)\b', caseSensitive: false).hasMatch(category) &&
        (index != VideoIndex.pirateBay || !adultVideo)) {
      continue;
    }
    if (item['trackerId'] != index.key || index == VideoIndex.eztv ||
        hash is! String || !_btih.hasMatch(hash) || title is! String ||
        title.trim().isEmpty || category is! String ||
        !videoCategory(category, title, broad: index == VideoIndex.pirateBay)) {
      continue;
    }
    final id = hash.toLowerCase();
    var name = _clean(title);
    var series = RegExp(r'\bTV\b').hasMatch(category);
    if (index == VideoIndex.nyaa) {
      name = name.replaceFirst(RegExp(r'^(?:\[[^\]]+\]\s*)+'), '');
      final episode = RegExp(r'\s+(?:-\s*|ep\s*)(\d{1,5})(?:v\d+)?(?=\s|$)',
          caseSensitive: false).firstMatch(name);
      if (episode != null && !RegExp(r'\b(?:19|20)\d\d\b').hasMatch(episode[1]!)) {
        series = true;
        name = name.replaceRange(episode.start, episode.end, ' E${episode[1]}');
      }
    }
    if (name.isEmpty) continue;
    final details = Uri.tryParse('${item['details']}');
    final trusted = details != null && details.scheme == 'https' &&
        details.userInfo.isEmpty && details.port == 443 &&
        const {'knaben.xyz', 'knaben.org', 'nyaa.si', '1337x.to', 'thepiratebay.org'}
            .contains(details.host);
    releases[id] = describeRelease(
      id: id, source: 'index_${index.key}', title: name,
      sourceUrl: trusted ? details : Uri.https('knaben.org', '/'),
      sizeBytes: _int(item['bytes']),
      seeders: _int(item['liveSeeders']) ?? _int(item['seeders']),
      addedOn: DateTime.tryParse('${item['date']}'),
      kind: series ? TitleKind.series : null,
    );
  }
  final total = data['total'];
  final count = _int(total is Map ? total['value'] : total);
  final next = offset + hits.length;
  return SourcePage(
    releases.values.toList(),
    nextCursor: count != null && next < count && hits.isNotEmpty ? '$next' : null,
  );
}

SourcePage parseEpisodes(String body, String imdb, {int page = 1}) {
  final data = _read(body);
  final count = _int(data['torrents_count']);
  if (count == 0) return const SourcePage([]);
  final episodes = data['torrents'];
  if (episodes is! List || !_imdb.hasMatch(imdb)) throw _invalid;
  final releases = <String, Release>{};
  for (final episode in episodes.whereType<Map>()) {
    final hash = episode['hash'];
    final title = episode['title'];
    final number = _int(episode['id']);
    if (hash is! String || !_btih.hasMatch(hash) || title is! String ||
        title.trim().isEmpty || number == null ||
        _int(episode['imdb_id']) != _int(imdb.substring(2))) {
      continue;
    }
    final id = hash.toLowerCase();
    releases[id] = describeRelease(
      id: id, source: 'index_eztv', title: _clean(title),
      sourceUrl: Uri.https('eztvx.to', '/ep/$number/'),
      sizeBytes: _int(episode['size_bytes']),
      seeders: _int(episode['seeds']),
      kind: TitleKind.series,
    );
  }
  if (episodes.isNotEmpty && releases.isEmpty) throw _invalid;
  return SourcePage(
    releases.values.toList(),
    nextCursor: count != null && page < 100 && page * 100 < count
        ? '$imdb:${page + 1}' : null,
  );
}

final _nonVideo = RegExp(
  r'\.(exe|msi|bat|cmd|scr|apk|dmg|zip|rar|7z|pdf|epub|mp3|flac|wav|m4a|ogg|srt|ass|jpg|png)$',
  caseSensitive: false,
);

bool _isVideoTitle(String title) =>
    videoCategory('', title, broad: true) ||
    RegExp(r'\b(480p|576p|4320p|4k|av1|xvid|h[. ]?26[45]|webrip|dvdrip|hdtv|s\d{1,2}e\d{1,3})\b',
        caseSensitive: false).hasMatch(title);

SourcePage _csvPage(String body, Uri url, String source) {
  final data = _read(body);
  final rows = data['torrents'];
  if (rows is! List) throw _invalid;
  final releases = <String, Release>{};
  var valid = false;
  for (final row in rows.whereType<Map>()) {
    final hash = row['infohash'];
    final name = row['name'];
    if (hash is! String || !_btih.hasMatch(hash) || name is! String ||
        name.trim().isEmpty) {
      continue;
    }
    valid = true;
    final title = name.trim();
    if (_nonVideo.hasMatch(title) || !_isVideoTitle(title)) continue;
    final id = hash.toLowerCase();
    final seconds = _int(row['created_unix']);
    releases[id] = describeRelease(
      id: id, source: source, title: _clean(title),
      sourceUrl: Uri.https(url.host, '/search', {'q': title}),
      sizeBytes: _int(row['size_bytes']), seeders: _int(row['seeders']),
      addedOn: seconds != null && seconds > 0 && seconds < 10000000000
          ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true)
          : null,
    );
  }
  if (rows.isNotEmpty && !valid) throw _invalid;
  final next = data['next']?.toString();
  return SourcePage(releases.values.toList(), nextCursor:
      rows.isNotEmpty && next != null && next.isNotEmpty && next.length <= 128 &&
          next != url.queryParameters['after'] ? next : null);
}

SourcePage _uindexPage(String body, Uri url, String source) {
  final doc = html.parse(body);
  if (doc.querySelector('#challenge-form, #cf-challenge-running') != null ||
      doc.querySelector('title')?.text.contains('Just a moment') == true) {
    throw const SourceException(SourceStatus.blocked);
  }
  final rows = doc.querySelectorAll('table.uk-table tbody tr');
  final releases = <String, Release>{};
  var valid = false;
  for (final row in rows) {
    final details = row.querySelector('a[href^="/details.php?id="]');
    final title = details?.text.trim() ?? '';
    final link = Uri.tryParse(details?.attributes['href'] ?? '');
    final category = Uri.tryParse(row.querySelector('a.uk-cat')?.attributes['href'] ?? '');
    final cat = _int(category?.queryParameters['c']);
    final magnet = row.querySelector('a[href^="magnet:?xt="]')?.attributes['href'];
    final xt = Uri.tryParse(magnet ?? '')?.queryParameters['xt'] ?? '';
    if (!xt.startsWith('urn:btih:') || !_btih.hasMatch(xt.substring(9)) ||
        title.isEmpty || link == null || cat == null) {
      continue;
    }
    valid = true;
    if (_nonVideo.hasMatch(title) || const {3, 5, 6}.contains(cat) ||
        (!const {1, 2, 7}.contains(cat) && !_isVideoTitle(title))) {
      continue;
    }
    final id = xt.substring(9).toLowerCase();
    final time = row.querySelector('td.c-age time')?.attributes['title'];
    releases[id] = describeRelease(
      id: id, source: source, title: _clean(title),
      sourceUrl: url.resolveUri(link),
      kind: cat == 2 ? TitleKind.series : null,
      sizeBytes: parseSize(row.querySelector('td.c-size')?.text.trim() ?? ''),
      seeders: _int(row.querySelector('td.c-seed')?.text.trim().replaceAll(',', '')),
      addedOn: DateTime.tryParse(time?.replaceFirst(' UTC', 'Z') ?? ''),
    );
  }
  if (!valid) {
    if (RegExp(r'no (results|torrents|matches)|nothing found', caseSensitive: false)
        .hasMatch(doc.body?.text ?? '')) {
      return const SourcePage([]);
    }
    throw _invalid;
  }
  final page = _int(url.queryParameters['page']) ?? 1;
  final more = doc.querySelectorAll('a[href]').any((a) {
    final link = Uri.tryParse(a.attributes['href']!);
    if (link == null) return false;
    final href = url.resolveUri(link);
    return href.host == url.host && href.path == url.path &&
        href.queryParameters['search'] == url.queryParameters['search'] &&
        _int(href.queryParameters['page']) == page + 1;
  });
  return SourcePage(releases.values.toList(), nextCursor: more ? (page + 1).toString() : null);
}
