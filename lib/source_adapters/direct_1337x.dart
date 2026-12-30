import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html;

import '../search/models.dart';
import '../search/title_parser.dart';
import '../sources/release_source.dart';
import '../sources/source_http.dart';

const _host = '1337x.to';
const _movies = {1, 2, 3, 4, 42, 54, 55, 66, 70, 73, 76};
const _shows = {5, 6, 7, 41, 71, 74, 75};
const _otherVideo = {9, 25, 28, 78, 79, 80, 81};
const _badPage = SourceException(SourceStatus.parseError);
final _detail = RegExp(r'^/torrent/([1-9]\d*)/[^/]+/?$');
final _magnet = RegExp(r'^urn:btih:([a-f0-9]{40})$', caseSensitive: false);

String? _number(Uri uri) {
  if (uri.scheme != 'https' || uri.host != _host || uri.port != 443 ||
      uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
    return null;
  }
  return _detail.firstMatch(uri.path)?[1];
}

Uri _search(String title, int page) => Uri(
  scheme: 'https', host: _host, pathSegments: ['search', title, '$page', ''],
);

Future<SourcePage> direct1337Search(
  Dio dio, String title, int page, CancelSignal cancel,
) async {
  if (page < 1 || title == '.' || title == '..') throw _badPage;
  final url = _search(title, page);
  final response = await sourceRequest(dio, url, cancel: cancel);
  ensureSuccess(response);
  final doc = html.parse(responseText(response));
  final rows = doc.querySelectorAll('table tr');
  final results = <String, Release>{};
  var recognized = false;
  for (final row in rows) {
    final anchor = row.querySelector('td a[href^="/torrent/"]');
    if (anchor == null) continue;
    final raw = Uri.tryParse(anchor.attributes['href']!);
    if (raw == null) continue;
    final detail = url.resolveUri(raw);
    final number = _number(detail);
    if (number == null) continue;
    recognized = true;
    final category = row.querySelector('a[href^="/sub/"]')?.attributes['href'];
    final sub = category == null ? null : int.tryParse(category.split('/')[2]);
    final name = anchor.text.trim().replaceAll(RegExp(r'[._\s]+'), ' ');
    if (name.isEmpty) continue;
    final television = _shows.contains(sub);
    if (!television && !_movies.contains(sub) && !_otherVideo.contains(sub)) {
      if (sub != null || !RegExp(r'\b(720p|1080p|2160p|hevc|mkv|mp4|web-dl|bdrip)\b',
          caseSensitive: false).hasMatch(name)) {
        continue;
      }
    }
    final size = row.querySelector('td[class^="coll-4"]');
    size?.querySelectorAll('span').forEach((e) => e.remove());
    final seeds = row.querySelector('td[class^="coll-2"]')?.text ?? '';
    results[number] = describeRelease(
      source: 'index_1337x', id: 'page:$number', sourceUrl: detail,
      title: name, kind: television ? TitleKind.series : null,
      sizeBytes: parseSize(size?.text ?? ''),
      seeders: int.tryParse(seeds.replaceAll(',', '').trim()),
    );
  }
  if (!recognized && !RegExp(r'no (?:torrents|results|matches)(?: were)? found',
      caseSensitive: false).hasMatch(doc.body?.text ?? '')) {
    throw _badPage;
  }
  final next = _search(title, page + 1);
  final hasNext = doc.querySelectorAll('a[href]').any((a) {
    final link = Uri.tryParse(a.attributes['href']!);
    return link != null && url.resolveUri(link) == next;
  });
  return SourcePage(results.values.toList(), nextCursor: hasNext ? 'page:${page + 1}' : null);
}

/// Після відновлення з кешу перевіряємо і домен, і номер роздачі.
/// Від сторонньої сторінки беремо лише infohash, без довільних адрес.
Future<String> direct1337Hash(Dio dio, Release release, CancelSignal cancel) async {
  final number = _number(release.sourceUrl);
  if (release.source != 'index_1337x' || number == null || release.id != 'page:$number') {
    throw _badPage;
  }
  final response = await sourceRequest(dio, release.sourceUrl, cancel: cancel);
  ensureSuccess(response);
  final doc = html.parse(responseText(response));
  for (final a in doc.querySelectorAll('ul li a[href^="magnet:"]')) {
    final link = Uri.tryParse(a.attributes['href']!);
    if (link == null) continue;
    final match = _magnet.firstMatch(link.queryParameters['xt'] ?? '');
    if (match != null) return match[1]!.toLowerCase();
  }
  throw _badPage;
}
