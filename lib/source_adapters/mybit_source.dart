import 'package:dio/dio.dart';
import 'package:html/parser.dart' show parse;

import '../search/models.dart';
import '../search/title_parser.dart';
import '../torrent/torrent_data.dart';
import '../sources/release_source.dart';
import '../sources/source_http.dart';

final _home = Uri.https('mybit.at.ua', '/');
final _entry = RegExp(r'/(\d+)-\d+-\d+-(\d+)$');

Uri? _local(Uri page, String href) {
  final uri = Uri.tryParse(href);
  if (uri == null || href.isEmpty) return null;
  final resolved = page.resolveUri(uri);
  return resolved.scheme == 'https' && resolved.userInfo.isEmpty &&
          resolved.origin == _home.origin
      ? resolved
      : null;
}

class MyBitSource implements TorrentSource, OptionalSource {
  MyBitSource(this.dio);
  final Dio dio;

  @override
  String get id => 'mybit';
  @override
  String get displayName => 'myBit';
  @override
  Duration get timeout => const Duration(seconds: 20);

  @override
  Future<SourcePage> search(
    SearchQuery query, {String? cursor, required CancelSignal cancel}
  ) async {
    if (query.title.trim().isEmpty) return const SourcePage([]);
    final uri = Uri.https('mybit.at.ua', '/search/', {'q': query.title, 't': '0'});
    final response = await sourceRequest(dio, uri, cancel: cancel);
    ensureSuccess(response);
    return parseMyBit(responseText(response));
  }

  @override
  Future<TorrentData> loadTorrent(
    Release release, {required CancelSignal cancel}
  ) async {
    final page = _local(_home, release.sourceUrl.toString());
    if (page == null || !page.path.startsWith('/load/')) {
      throw const SourceException(SourceStatus.failed);
    }
    final response = await sourceRequest(dio, page, cancel: cancel);
    ensureSuccess(response);
    var url = myBitDownload(responseText(response), page);
    for (var i = 0; i < 4 && url != null; i++) {
      final file = await sourceRequest(dio, url, cancel: cancel);
      if ((file.statusCode ?? 0) ~/ 100 != 3) {
        ensureSuccess(file);
        return parseTorrent(file);
      }
      url = _local(url, file.headers.value('location') ?? '');
    }
    throw const SourceException(SourceStatus.parseError);
  }
}

SourcePage parseMyBit(String body) {
  final items = <String, Release>{};
  for (final link in parse(body).querySelectorAll('.eTitle a[href]')) {
    final url = _local(_home, link.attributes['href']!);
    if (url == null || !url.path.startsWith('/load/')) continue;
    final match = _entry.firstMatch(url.path);
    final title = link.text.trim();
    if (match == null || title.isEmpty) continue;
    final section = url.pathSegments[1];
    if (!section.startsWith('film') && !section.startsWith('serial') &&
        !section.startsWith('mult')) {
      continue;
    }
    final id = match[2]!;
    items.putIfAbsent(id, () => describeRelease(
      id: id, source: 'mybit', title: title, sourceUrl: url,
      kind: section.contains('serial') ? TitleKind.series : TitleKind.film,
    ));
  }
  return SourcePage(items.values.toList());
}

Uri? myBitDownload(String body, Uri page) {
  for (final link in parse(body).querySelectorAll('a[href]')) {
    final href = link.attributes['href']!;
    if (href.endsWith('.torrent') || href.contains('/load/0-0-0-')) {
      final url = _local(page, href);
      if (url != null && url != page) return url;
    }
  }
  return null;
}
