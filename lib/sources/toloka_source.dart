import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import '../search/models.dart';
import '../search/title_parser.dart';
import '../torrent/torrent_data.dart';
import 'release_source.dart';
import 'site_client.dart';
import 'source_http.dart';

final tolokaBase = Uri.https('toloka.to', '/');

/// Толока через сторінку tracker.php із сесією користувача.
class TolokaSource
    implements
        AccountSource,
        LatestSource,
        PreviewSource,
        ScreenshotSource,
        TorrentSource {
  TolokaSource(
    this._site, {
    this.previewGap = const Duration(milliseconds: 700),
  });

  static const sourceId = 'toloka';
  static const _cooldown = Duration(minutes: 1);

  final SiteClient _site;

  /// Пауза між запитами постів, щоб не навантажувати сайт.
  final Duration previewGap;

  final _previews = <String, TolokaPost>{};
  Future<void> _previewQueue = Future.value();
  DateTime? _previewsPausedUntil;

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
  Future<Uri?> findPreview(
    Release release, {
    required CancelSignal cancel,
  }) async => (await _post(release.id, cancel))?.preview;

  /// Ті самі дані, що й для прев’ю, тому сторінка теми не вантажиться двічі.
  @override
  Future<List<Screenshot>> findScreenshots(
    Release release, {
    required CancelSignal cancel,
  }) async => (await _post(release.id, cancel))?.screenshots ?? const [];

  Future<TolokaPost?> _post(String topicId, CancelSignal cancel) {
    final result = _previewQueue.then((_) => _loadPost(topicId, cancel));
    _previewQueue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<TolokaPost?> _loadPost(String topicId, CancelSignal cancel) async {
    // Картка могла зникнути з екрана, поки чекала черги.
    if (cancel.isCancelled) return null;
    if (_previews.containsKey(topicId)) return _previews[topicId];
    if (_previewsPausedUntil?.isAfter(DateTime.now()) ?? false) return null;
    try {
      final page = await _site.page(Uri(path: 't$topicId'), cancel);
      return _previews[topicId] = await compute(parseTolokaPost, page);
    } on SourceException catch (e) {
      if (e.status == SourceStatus.rateLimited ||
          e.status == SourceStatus.blocked) {
        _previewsPausedUntil = DateTime.now().add(_cooldown);
      }
      return null;
    } finally {
      await Future<void>.delayed(previewGap);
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
typedef TolokaPost = ({Uri? preview, List<Screenshot> screenshots});

TolokaPost parseTolokaPost(String body) {
  final post = html.parse(body).querySelector('.postbody');
  if (post == null) return (preview: null, screenshots: const []);
  // Повідомлення може складатися з кількох .postbody в одній клітинці.
  final container = _closest(post, 'td') ?? post;
  final preview = container
      .querySelectorAll('img[src]')
      .map((i) => imageUrl(i.attributes['src'], base: tolokaBase))
      .nonNulls
      .where(
        (uri) =>
            uri.host != tolokaBase.host ||
            !RegExp('^/(?:templates|images)/').hasMatch(uri.path),
      )
      .firstOrNull;
  return (
    preview: preview,
    screenshots: [
      for (final image in descriptionImages(
        container,
        base: tolokaBase,
        ownFiles: true,
      ))
        if (image.thumbnail != preview) image,
    ],
  );
}
