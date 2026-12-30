import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html;

import '../search/models.dart';
import '../search/title_parser.dart';
import '../torrent/torrent_data.dart';
import '../sources/release_source.dart';
import '../sources/source_http.dart';

final _home = Uri.https('uakino.best', '/');
final _download = RegExp(r'^/download/(\d+)/torrent/?$');
final _movie = RegExp(r'/(\d+)-[^/]+\.html$');

bool _local(Uri url) => url.isScheme('https') && url.host == _home.host &&
    url.port == 443 && url.userInfo.isEmpty;

String? uaKinoId(String text) {
  final url = Uri.tryParse(text.trim());
  if (url == null || !_local(url)) return null;
  return _download.firstMatch(url.path)?[1];
}

Uri _file(String id) => _home.resolve('/download/$id/torrent/');

class UaKinoSource implements TorrentSource, OptionalSource {
  UaKinoSource(this.dio);
  final Dio dio;

  @override
  String get id => 'uakino';
  @override
  String get displayName => 'UAKino';
  @override
  Duration get timeout => const Duration(seconds: 35);

  @override
  Future<SourcePage> search(
    SearchQuery query, {String? cursor, required CancelSignal cancel}
  ) async {
    final title = query.title.trim();
    if (title.isEmpty) return const SourcePage([]);
    final uri = _home.replace(path: '/index.php', queryParameters: {
      'do': 'search', 'subaction': 'search', 'story': title,
    });
    final response = await sourceRequest(dio, uri, cancel: cancel);
    ensureSuccess(response);
    final pages = uaKinoPages(responseText(response));
    final releases = <String, Release>{};
    SourceException? failure;
    // Переглядаємо видачу частинами, щоб не завантажувати всі сторінки разом.
    final offset = int.tryParse(cursor ?? '') ?? 0;
    for (final page in pages.skip(offset).take(3)) {
      if (cancel.isCancelled) break;
      try {
        final data = await sourceRequest(dio, page, cancel: cancel);
        ensureSuccess(data);
        final body = responseText(data);
        var rows = uaKinoRows(body, page);
        if (rows.isEmpty && (body.contains('toloka.php') || body.contains('Пошук торрент роздач'))) {
          final request = uaKinoTableRequest(body, page);
          if (request != null) {
            final table = await sourceRequest(
              dio, request.url, form: request.form, cancel: cancel,
              headers: {'Referer': '$page', 'X-Requested-With': 'XMLHttpRequest'},
            );
            ensureSuccess(table);
            rows = uaKinoRows(responseText(table), page);
          } else if (body.contains('Пошук торрент роздач')) {
            failure = const SourceException(SourceStatus.parseError);
          }
        }
        for (final row in rows) {
          releases[row.id] = row;
        }
      } on SourceException catch (e) {
        if (e.status == SourceStatus.blocked || e.status == SourceStatus.rateLimited) rethrow;
        failure = e;
      }
    }
    if (releases.isEmpty && failure != null) throw failure;
    return SourcePage(
      releases.values.toList(),
      nextCursor: offset + 3 < pages.length ? '${offset + 3}' : null,
    );
  }

  @override
  Future<TorrentData> loadTorrent(
    Release release, {required CancelSignal cancel}
  ) async {
    if (!RegExp(r'^\d+$').hasMatch(release.id)) {
      throw const SourceException(SourceStatus.failed);
    }
    final response = await sourceRequest(
      dio, _file(release.id), cancel: cancel,
      headers: {'Referer': _local(release.sourceUrl) ? '${release.sourceUrl}' : '$_home'},
    );
    ensureSuccess(response);
    return parseTorrent(response);
  }
}

Set<Uri> uaKinoPages(String body) {
  final pages = <Uri>{};
  for (final a in html.parse(body).querySelectorAll('#dle-content a.movie-title[href]')) {
    final link = Uri.tryParse(a.attributes['href']!);
    if (link == null) continue;
    final page = _home.resolveUri(link);
    if (!_local(page) || !_movie.hasMatch(page.path)) continue;
    pages.add(_home.resolve(page.path.replaceFirst(RegExp(r'\.html$'), '/download.html')));
  }
  return pages;
}

/// Читаємо лише дані форми таблиці. Не виконуємо JS сторінки.
({Uri url, Map<String, String>? form})? uaKinoTableRequest(String body, Uri page) {
  final endpoint = RegExp(r'''/engine/ajax/toloka\.php(\?[^'"\s]*)?''').firstMatch(body);
  if (endpoint == null) return null;
  final url = _home.resolve(endpoint[0]!.replaceAll('&amp;', '&'));
  if (url.hasQuery && !url.query.contains('+')) return (url: url, form: null);
  final snippet = body.substring(endpoint.end).split('});').first;
  final args = RegExp(r'''(?:data\s*:\s*|^\s*['"]\s*,\s*)\{([^{}]{1,800})\}''')
      .firstMatch(snippet)?[1];
  final values = <String, String>{};
  if (args != null) {
    final pair = RegExp(r'''['"]?(\w+)['"]?\s*:\s*(?:'([^']*)'|"([^"]*)"|(\d+))''');
    for (final field in pair.allMatches(args)) {
      values[field[1]!] = field[2] ?? field[3] ?? field[4]!;
    }
  }
  final movieId = RegExp(r'/(\d+)-[^/]+/download\.html$').firstMatch(page.path)?[1];
  if (values.isEmpty && movieId != null) values['id'] = movieId;
  if (values.isEmpty) return null;
  final start = endpoint.start > 250 ? endpoint.start - 250 : 0;
  final method = body.substring(start, endpoint.start) + snippet.split('data:').first;
  if (RegExp(r'''\.get\(|(?:type|method)\s*:\s*['"]get''', caseSensitive: false).hasMatch(method)) {
    return (url: url.replace(queryParameters: values), form: null);
  }
  return (url: url, form: values);
}

List<Release> uaKinoRows(String body, Uri page) {
  final releases = <Release>[];
  final rows = body.contains('<table') || body.contains('<html')
      ? html.parse(body).querySelectorAll('tr')
      : html.parseFragment(body, container: 'tbody').querySelectorAll('tr');
  for (final row in rows) {
    final cells = row.querySelectorAll('th,td').map((e) => e.text.trim()).toList();
    if (cells.isEmpty) continue;
    final href = row.querySelector('a[href*="/torrent/"]')?.attributes['href'];
    final link = href == null ? null : Uri.tryParse(href);
    if (link == null) continue;
    final id = uaKinoId(_home.resolveUri(link).toString());
    if (id == null) continue;
    final sizeAt = cells.indexWhere((text) => parseSize(text) != null);
    final name = cells.firstWhere((s) => s.isNotEmpty, orElse: () => '');
    if (name.isEmpty) continue;
    releases.add(describeRelease(
      id: id, source: 'uakino', title: name, sourceUrl: page,
      sizeBytes: sizeAt < 0 ? null : parseSize(cells[sizeAt]),
      seeders: sizeAt >= 0 && sizeAt + 1 < cells.length
          ? int.tryParse(cells[sizeAt + 1]) : null,
    ));
  }
  return releases;
}
