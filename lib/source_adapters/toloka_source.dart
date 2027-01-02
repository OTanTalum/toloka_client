import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import '../search/models.dart';
import '../search/title_parser.dart';
import '../torrent/torrent_data.dart';
import '../sources/release_source.dart';
import '../sources/request_queue.dart';
import '../sources/site_client.dart';
import '../sources/source_http.dart';

final tolokaBase = Uri.https('toloka.to', '/');

/// Толока через сторінку tracker.php із сесією користувача.
class TolokaSource
    implements
        AccountSource,
        PagedLatestSource,
        ArtworkSource,
        ScreenshotSource,
        TorrentSource {
  TolokaSource(this._site, {this.pageGap = const Duration(milliseconds: 700)});

  static const sourceId = 'toloka';

  final SiteClient _site;

  /// Пауза між запитами постів, щоб не навантажувати сайт.
  final Duration pageGap;

  late final _posts = RequestQueue<ReleaseImages>(
    (id, cancel) async =>
        compute(parseTolokaPost, await _site.page(Uri(path: 't$id'), cancel)),
    gap: pageGap,
  );

  @override
  String get id => sourceId;
  @override
  String get displayName => 'Толока';
  @override
  Duration get timeout => const Duration(seconds: 20);

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    final page = await _site.page(
      Uri(
        path: 'tracker.php',
        queryParameters: {'nm': query.title, 'start': ?cursor},
      ),
      cancel,
    );
    return compute(parseTolokaSearch, page);
  }

  /// Трекер без назви у запиті показує останні роздачі.
  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async => compute(
    parseTolokaSearch,
    await _site.page(Uri(path: 'tracker.php'), cancel),
  );

  @override
  Future<SourcePage> latestAfter(
    String cursor, {
    required CancelSignal cancel,
  }) async => compute(
    parseTolokaSearch,
    await _site.page(
      Uri(path: 'tracker.php', queryParameters: {'start': cursor}),
      cancel,
    ),
  );

  @override
  Future<void> login(String username, String password) async {
    await _site.clearSession();
    final cancel = CancelSignal();
    await _site.request(Uri(path: 'login.php'), cancel);
    await _site.request(
      Uri(path: 'login.php'),
      cancel,
      form: {
        'username': username,
        'password': password,
        'autologin': 'on',
        'ssl': 'on',
        'redirect': '',
        'login': 'Вхід',
      },
    );
    await verify();
  }

  @override
  Future<void> logout() => _site.clearSession();

  @override
  Future<void> verify() async {
    final page = await _site.page(Uri(path: 'tracker.php'), CancelSignal());
    ensureSignedIn(html.parse(page));
  }

  @override
  Future<TorrentData> loadTorrent(
    Release release, {
    required CancelSignal cancel,
  }) async {
    final url =
        release.torrentUrl ??
        findTolokaTorrent(
          html.parse(await _site.page(Uri(path: 't${release.id}'), cancel)),
        );
    if (url == null) throw const SourceException(SourceStatus.parseError);
    return _site.torrent(url, cancel);
  }

  @override
  Future<Artwork> findArtwork(
    Release release, {
    required CancelSignal cancel,
  }) async => (await _posts.get(release.id, cancel)).artwork;

  /// Ті самі дані, що й для постера, тому сторінка теми не вантажиться двічі.
  @override
  Future<List<Screenshot>> findScreenshots(
    Release release, {
    required CancelSignal cancel,
  }) async {
    try {
      return (await _posts.get(release.id, cancel, urgent: true)).screenshots;
    } on SourceException {
      return const [];
    }
  }
}

final _topicHref = RegExp(
  r'^(?:https://toloka\.to/|/)?t([1-9]\d{0,9})/?(?:[?#].*)?$',
);
final _downloadHref = RegExp(
  r'^(?:https://toloka\.to/|/)?download\.php\?(?:.*&)?id=\d+',
);
final _logoutText = RegExp(
  r'^(?:Вихід|Вийти|Logout|Log out)(?:$|\s*\[)',
  caseSensitive: false,
);
final _logoutHref = RegExp(r'login\.php\?.*\blogout=true');
final _nothingFound = RegExp(
  'нічого не знайдено|Пошук дав 0 результат',
  caseSensitive: false,
);

void ensureSignedIn(Document page) {
  final hasPassword = page.querySelector('input[type=password]') != null;
  final links = page.querySelectorAll('a[href]');
  if (!hasPassword && links.any(_isLogout)) return;
  final hasLogin = links.any(
    (a) => a.attributes['href']!.contains('login.php'),
  );
  throw SourceException(
    hasPassword || hasLogin
        ? SourceStatus.authRequired
        : SourceStatus.parseError,
  );
}

bool _isLogout(Element link) {
  final text = link.text.trim();
  return _logoutText.hasMatch(
        text.isEmpty ? link.attributes['title'] ?? '' : text,
      ) ||
      _logoutHref.hasMatch(link.attributes['href']!);
}

SourcePage parseTolokaSearch(String body) {
  final page = html.parse(body);
  ensureSignedIn(page);
  final releases = <String, Release>{};
  for (final link in page.querySelectorAll(
    'tr a.genmed[href], tr a.topictitle[href]',
  )) {
    final topicId = _topicHref.firstMatch(link.attributes['href']!)?[1];
    final title = link.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (topicId == null || title.isEmpty) continue;
    final cells = _cellsByColumn(link);
    releases[topicId] = describeRelease(
      id: topicId,
      source: TolokaSource.sourceId,
      title: title,
      sourceUrl: tolokaBase.resolve('t$topicId'),
      torrentUrl: findTolokaTorrent(_closest(link, 'tr')),
      sizeBytes: parseSize(cells['Розмір'] ?? ''),
      seeders: int.tryParse(cells['Роздають'] ?? ''),
      addedOn: _parseDate(cells['Написане'] ?? ''),
      kind: parseCategory(cells['Розділ'] ?? ''),
    );
  }
  if (releases.isEmpty && !_nothingFound.hasMatch(page.body?.text ?? '')) {
    throw const SourceException(SourceStatus.parseError);
  }
  return SourcePage(releases.values.toList(), nextCursor: _nextStart(page));
}

/// Magnet або посилання на .torrent у рядку пошуку чи на сторінці теми.
Uri? findTolokaTorrent(Node? node) {
  final links = switch (node) {
    Document() => node.querySelectorAll('a[href]'),
    Element() => node.querySelectorAll('a[href]'),
    _ => const <Element>[],
  }.map((a) => a.attributes['href']!.trim());
  final href =
      links.where((h) => h.startsWith('magnet:?')).firstOrNull ??
      links.where((h) => _downloadHref.hasMatch(h)).firstOrNull;
  if (href == null) return null;
  final uri = Uri.tryParse(href);
  return uri == null || uri.isScheme('magnet')
      ? uri
      : tolokaBase.resolveUri(uri);
}

Element? _closest(Element element, String tag) {
  Element? current = element;
  while (current != null && current.localName != tag) {
    current = current.parent;
  }
  return current;
}

/// Текст клітинок рядка за атрибутом title заголовка колонки.
Map<String, String> _cellsByColumn(Element link) {
  final row = _closest(link, 'tr');
  final table = _closest(link, 'table');
  if (row == null || table == null) return const {};
  final headers = table
      .querySelectorAll('th')
      .map((th) => th.attributes['title'] ?? '')
      .toList();
  final cells = row.children.where((c) => c.localName == 'td').toList();
  if (headers.length != cells.length) return const {};
  return {
    for (final (i, header) in headers.indexed) header: cells[i].text.trim(),
  };
}

/// Дати на сайті мають вигляд 2025-04-16 або 16.04.25.
DateTime? _parseDate(String text) {
  final iso = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(text);
  if (iso != null) {
    return DateTime.utc(
      int.parse(iso[1]!),
      int.parse(iso[2]!),
      int.parse(iso[3]!),
    );
  }
  final short = RegExp(r'(\d{2})\.(\d{2})\.(\d{2,4})').firstMatch(text);
  if (short == null) return null;
  final year = int.parse(short[3]!);
  return DateTime.utc(
    year < 100 ? 2000 + year : year,
    int.parse(short[2]!),
    int.parse(short[1]!),
  );
}

/// Найменше зміщення у навігації, більше за поточну сторінку.
String? _nextStart(Document page) {
  final current = page.querySelector('.navigation b')?.text.trim();
  final offsets = {
    for (final a in page.querySelectorAll('.navigation a[href]'))
      if ((int.tryParse(a.text.trim()) ?? 0) >
          (int.tryParse(current ?? '') ?? 1))
        ?int.tryParse(
          Uri.tryParse(a.attributes['href']!)?.queryParameters['start'] ?? '',
        ),
  }.toList()..sort();
  return offsets.isEmpty ? null : '${offsets.first}';
}

/// Зображення першого посту: постер і скріншоти після нього.
ReleaseImages parseTolokaPost(String body) {
  final post = html.parse(body).querySelector('.postbody');
  if (post == null) return (artwork: noArtwork, screenshots: const []);
  // Повідомлення може складатися з кількох .postbody в одній клітинці.
  final container = _closest(post, 'td') ?? post;
  final poster = container
      .querySelectorAll('img[src]')
      .map((i) => imageUrl(i.attributes['src'], base: tolokaBase))
      .nonNulls
      .where(
        (uri) =>
            uri.host != tolokaBase.host ||
            !RegExp('^/(?:templates|images)/').hasMatch(uri.path),
      )
      .firstOrNull;
  final screenshots = [
    for (final image in descriptionImages(
      container,
      base: tolokaBase,
      ownFiles: true,
    ))
      if (image.thumbnail != poster) image,
  ];
  return (
    artwork: (poster: poster, wide: screenshots.firstOrNull?.full),
    screenshots: screenshots,
  );
}
