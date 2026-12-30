import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:xml/xml.dart';

import '../search/models.dart';
import '../search/title_parser.dart';
import '../torrent/torrent_data.dart';
import '../sources/release_source.dart';
import '../sources/source_http.dart';

const jackettNames = [
  '1337x', 'YTS', 'Knaben', 'The Pirate Bay', 'LimeTorrents',
  'ShowRSS', 'Torrents.csv', 'Torrent Downloads', 'TheRARBG', 'UIndex',
  'Nyaa', 'Anime Tosho', 'SubsPlease', 'Shana Project', 'Tokyo Tosho',
  'AniRena', 'ACG.RIP', 'Mikan', 'Bangumi Moe', 'dmhy',
  'TorrentLeech', 'IPTorrents', 'FileList', 'PassThePopcorn',
  'BroadcasTheNet', 'BeyondHD', 'Blutopia', 'PrivateHD', 'Aither',
  'AvistaZ', 'CinemaZ', 'SportsCult',
];

final _id = RegExp(r'^[a-zA-Z0-9_-]+$');
String _slug(String name) =>
    name.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

Uri jackettBase(String value) {
  final url = Uri.tryParse(value.trim());
  if (url == null || url.host.isEmpty || url.hasQuery || url.hasFragment ||
      url.userInfo.isNotEmpty ||
      !(url.scheme == 'https' ||
          (url.scheme == 'http' &&
              const {'localhost', '127.0.0.1', '::1'}.contains(url.host)))) {
    throw const FormatException();
  }
  return url.path.endsWith('/') ? url : url.replace(path: '${url.path}/');
}

class Jackett {
  Jackett(this.base, this.key);
  final Uri base;
  final String key;

  Future<XmlElement> _request(
    Dio dio, String indexer, Map<String, String> params, CancelSignal cancel,
  ) async {
    final uri = base.resolve('api/v2.0/indexers/$indexer/results/torznab/api');
    final response = await sourceRequest(
      dio, uri.replace(queryParameters: {...params, 'apikey': key}),
      cancel: cancel,
    );
    ensureSuccess(response);
    return _root(responseText(response));
  }

  Future<Map<String, String>> discover(Dio dio, CancelSignal cancel) async {
    final root = await _request(
      dio, 'all', {'t': 'indexers', 'configured': 'true'}, cancel,
    );
    return configuredIndexers(root);
  }
}

XmlElement _root(String body) {
  try {
    final root = XmlDocument.parse(body).rootElement;
    if (root.localName == 'error') {
      throw const SourceException(SourceStatus.failed);
    }
    return root;
  } on SourceException {
    rethrow;
  } catch (_) {
    // Не передаємо в журнал XML із приватними адресами.
    throw const SourceException(SourceStatus.parseError);
  }
}

String? _field(XmlElement item, String name) =>
    item.childElements.where((e) => e.localName == name).firstOrNull?.innerText.trim();

Map<String, String> configuredIndexers(XmlElement root) {
  if (root.localName != 'indexers') {
    throw const SourceException(SourceStatus.parseError);
  }
  final allowed = {
    for (final name in jackettNames) _slug(name): name,
    'nyaasi': 'Nyaa', 'ytsag': 'YTS', 'ytsmx': 'YTS',
    'tpb': 'The Pirate Bay', 'btn': 'BroadcasTheNet',
    'ptp': 'PassThePopcorn', 'bhd': 'BeyondHD', 'ipt': 'IPTorrents',
  };
  final result = <String, String>{};
  for (final node in root.findElements('indexer')) {
    final id = node.getAttribute('id') ?? '';
    if (!_id.hasMatch(id) || node.getAttribute('configured') == 'false' ||
        const {'all', 'public', 'private', 'semi-private'}.contains(id)) {
      continue;
    }
    final title = (_field(node, 'title') ?? '').split(' (').first;
    final name = allowed[_slug(id)] ?? allowed[_slug(title)];
    if (name != null) result[id] = name;
  }
  return result;
}

class JackettSource implements TorrentSource, OptionalSource, SearchPolicy {
  @override
  bool get supportsImdb => false;
  @override
  String get cacheKey => displayName == 'The Pirate Bay' ? '$id:video:$adultVideo' : id;

  JackettSource(this.dio, this.server, this.indexer, this.displayName, {this.adultVideo = false});
  final bool adultVideo;
  final Dio dio;
  final Jackett server;
  final String indexer;
  @override
  final String displayName;
  @override
  String get id => 'jackett_$indexer';
  @override
  Duration get timeout => const Duration(seconds: 22);

  @override
  Future<SourcePage> search(
    SearchQuery query, {String? cursor, required CancelSignal cancel}
  ) async {
    final title = query.title.trim();
    if (title.isEmpty) return const SourcePage([]);
    final root = await server._request(dio, indexer, {
      't': 'search', 'q': title,
      if (displayName != 'The Pirate Bay') 'cat': '2000,5000',
    }, cancel);
    return parseFeed(root, title);
  }

  SourcePage parseFeed(XmlElement root, String query) {
    final channel = root.getElement('channel');
    if (channel == null) throw const SourceException(SourceStatus.parseError);
    return SourcePage([
      for (final item in channel.findElements('item')) ?_release(item, query),
    ]);
  }

  Release? _release(XmlElement item, String query) {
    final attrs = {
      for (final e in item.childElements)
        if (e.localName == 'attr') e.getAttribute('name'): e.getAttribute('value'),
    };
    final title = _field(item, 'title') ?? '';
    if (displayName == 'The Pirate Bay') {
      final categories = item.childElements
          .where((e) => e.localName == 'attr' && e.getAttribute('name') == 'category')
          .map((e) => int.tryParse(e.getAttribute('value') ?? ''))
          .whereType<int>();
      if (categories.contains(6060) ||
          (!adultVideo && categories.any((c) => c ~/ 1000 == 6))) {
        return null;
      }
      final video = categories.any((c) => c ~/ 1000 == 2 || c ~/ 1000 == 5 ||
          c == 3020 || const {6010, 6020, 6030, 6040, 6045, 6080, 6090}.contains(c));
      if (!video && !RegExp(r'\b(480p|720p|1080[pi]|2160p|x26[45]|hevc|mkv|mp4|avi|webm|mov|m4v)\b',
          caseSensitive: false).hasMatch(title)) {
        return null;
      }
    }
    final enclosure = item.getElement('enclosure');
    final link = attrs['magneturl'] ?? enclosure?.getAttribute('url') ??
        _field(item, 'link') ?? '';
    final url = Uri.tryParse(link);
    if (title.isEmpty || url == null || !_allowed(url)) return null;
    final identity = attrs['infohash'] ?? '$title|${_field(item, 'size')}';
    final hash = sha256.convert(utf8.encode(identity));
    // Кеш не зберігає torrentUrl. Для повторного пошуку потрібен запит,
    // а не адреса завантаження з ключем Jackett.
    final date = _field(item, 'pubDate');
    DateTime? added;
    if (date != null) {
      try {
        added = HttpDate.parse(date.replaceFirst(' +0000', ' GMT'));
      } catch (_) {
        // Не всі індексатори дають дату в GMT.
      }
    }
    return describeRelease(
      source: id, id: '$hash', title: title,
      sourceUrl: Uri(scheme: 'jackett', path: indexer, queryParameters: {'q': query}),
      torrentUrl: url,
      sizeBytes: int.tryParse(_field(item, 'size') ?? enclosure?.getAttribute('length') ?? ''),
      seeders: int.tryParse(attrs['seeders'] ?? ''),
      addedOn: added,
    );
  }

  bool _allowed(Uri uri) {
    if (uri.isScheme('magnet')) {
      return RegExp(r'(?:\?|&)xt=urn:btih:', caseSensitive: false).hasMatch(uri.toString());
    }
    return (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty && uri.userInfo.isEmpty &&
        uri.origin == server.base.origin &&
        uri.path.startsWith(server.base.path);
  }

  @override
  Future<TorrentData> loadTorrent(
    Release release, {required CancelSignal cancel}
  ) async {
    var uri = release.torrentUrl;
    if (uri == null) {
      final query = release.sourceUrl.queryParameters['q'] ?? release.title;
      final page = await search(SearchQuery(title: query), cancel: cancel);
      uri = page.releases.where((r) => r.id == release.id).firstOrNull?.torrentUrl;
    }
    if (uri == null || !_allowed(uri)) {
      throw const SourceException(SourceStatus.failed);
    }
    if (uri.isScheme('magnet')) return MagnetData(uri);
    final response = await sourceRequest(dio, uri, cancel: cancel);
    final location = Uri.tryParse(response.headers.value('location') ?? '');
    if ((response.statusCode ?? 0) ~/ 100 == 3 &&
        location != null && location.isScheme('magnet') && _allowed(location)) {
      return MagnetData(location);
    }
    ensureSuccess(response);
    return parseTorrent(response);
  }
}
