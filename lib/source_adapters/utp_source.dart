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

final utpBase = Uri.https('utp.to', '/');

/// UTP.to (рушій UNIT3D) через сторінку списку торентів.
class UtpSource
    implements
        AccountSource,
        ArtworkSource,
        PagedLatestSource,
        ScreenshotSource,
        TorrentSource {
  UtpSource(this._site, {this.pageGap = const Duration(milliseconds: 700)});

  static const sourceId = 'utp';

  final SiteClient _site;

  /// Пауза між запитами сторінок роздач, щоб не навантажувати сайт.
  final Duration pageGap;

  late final _pages = RequestQueue<ReleaseImages>(
    (id, cancel) async => compute(
      parseUtpImages,
      await _site.page(Uri(path: 'torrents/$id'), cancel),
    ),
    gap: pageGap,
  );

  @override
  String get id => sourceId;
  @override
  String get displayName => 'Утопія';
  @override
  Duration get timeout => const Duration(seconds: 20);

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    return _list({
      'name': query.title,
      'view': 'list',
      'perPage': '100',
      'page': ?cursor,
      // З фільтром дати найновіші релізи мають бути на першій сторінці.
      if (query.addedFrom != null) ..._newestFirst,
    }, cancel);
  }

  @override
  Future<SourcePage> latest({required CancelSignal cancel}) =>
      _list({'view': 'list', 'perPage': '100', ..._newestFirst}, cancel);

  @override
  Future<SourcePage> latestAfter(
    String cursor, {
    required CancelSignal cancel,
  }) => _list({
    'view': 'list',
    'perPage': '100',
    'page': cursor,
    ..._newestFirst,
  }, cancel);

  @override
  Future<Artwork> findArtwork(
    Release release, {
    required CancelSignal cancel,
  }) async => (await _pages.get(release.id, cancel)).artwork;

  @override
  Future<List<Screenshot>> findScreenshots(
    Release release, {
    required CancelSignal cancel,
  }) async {
    try {
      return (await _pages.get(release.id, cancel, urgent: true)).screenshots;
    } on SourceException {
      return const [];
    }
  }

  Future<SourcePage> _list(
    Map<String, String> parameters,
    CancelSignal cancel,
  ) async {
    final body = await _site.page(
      Uri(path: 'torrents', queryParameters: parameters),
      cancel,
    );
    final number = int.tryParse(parameters['page'] ?? '') ?? 1;
    return compute(_parseNumbered, (body, number));
  }

  @override
  Future<void> login(String username, String password) async {
    await _site.clearSession();
    final cancel = CancelSignal();
    final loginPage = Uri(path: 'login');
    final form = await _site.request(loginPage, cancel);
    ensureSuccess(form);
    final token = html
        .parse(responseText(form))
        .querySelector('form input[name=_token]')
        ?.attributes['value'];
    if (token == null) throw const SourceException(SourceStatus.parseError);

    final response = await _site.request(
      loginPage,
      cancel,
      form: {
        '_token': token,
        'username': username,
        'password': password,
        'remember': 'on',
      },
    );
    if (response.headers.value('location')?.contains('two-factor') ?? false) {
      await _site.clearSession();
      throw const SourceException(SourceStatus.twoFactor);
    }
    await verify();
  }

  @override
  Future<void> logout() => _site.clearSession();

  @override
  Future<void> verify() async {
    ensureUtpSignedIn(
      html.parse(await _site.page(Uri(path: 'torrents'), CancelSignal())),
    );
  }

  @override
  Future<TorrentData> loadTorrent(
    Release release, {
    required CancelSignal cancel,
  }) => _site.torrent(
    // Не magnet зі списку: торенти тут приватні, а для таких роздавачі не
    // надсилають списку файлів, тож magnet ніколи не відкрився б.
    Uri(path: 'torrents/download/${release.id}'),
    cancel,
  );
}

const _newestFirst = {'sortField': 'created_at', 'sortDirection': 'desc'};

/// Категорія та номер фільму в TMDB; 0 — номер не вказано.
final _similarHref = RegExp(
  r'/torrents/similar/([1-9]\d*\.[1-9]\d*)(?:[/?#]|$)',
);

/// Широке зображення TMDB у шапці сторінки роздачі.
final _backdrop = RegExp(r'https://image\.tmdb\.org/t/p/w1280/[\w-]+\.\w+');

ReleaseImages parseUtpImages(String body) {
  final page = html.parse(body);
  ensureUtpSignedIn(page);
  // Коментарі мають той самий клас, але без panel__body.
  final description = page.querySelector('.panel__body.bbcode-rendered');
  final images = description == null
      ? const <Screenshot>[]
      : descriptionImages(description, base: utpBase);
  final poster = _publicImage(
    page.querySelector('img.meta__poster')?.attributes['src'],
  );
  final backdrop = _backdrop.firstMatch(body)?[0];
  // Без даних TMDB постером стає перше зображення опису.
  final rest = poster == null ? images.skip(1) : images;
  return (
    artwork: (
      poster: poster ?? images.firstOrNull?.thumbnail,
      wide: backdrop == null ? rest.firstOrNull?.full : Uri.parse(backdrop),
    ),
    screenshots: images,
  );
}

/// Заглушка UNIT3D та зображення, доступні лише із сесією, не підходять.
Uri? _publicImage(String? source) {
  final uri = imageUrl(source, base: utpBase);
  return uri?.host == 'via.placeholder.com' || uri?.host == utpBase.host
      ? null
      : uri;
}

final _torrentHref = RegExp(
  r'^(?:https://utp\.to)?/torrents/([1-9]\d{0,11})/?(?:[?#].*)?$',
);

void ensureUtpSignedIn(Document page) {
  if (page.querySelector('input[type=password]') != null) {
    throw const SourceException(SourceStatus.authRequired);
  }
}

SourcePage _parseNumbered((String, int) input) =>
    parseUtpSearch(input.$1, number: input.$2);

/// [number] — номер цієї сторінки: кнопка «Далі» не містить адреси.
SourcePage parseUtpSearch(String body, {int number = 1}) {
  final page = html.parse(body);
  ensureUtpSignedIn(page);
  final releases = [
    for (final row in page.querySelectorAll('tr[data-torrent-id]'))
      ?_parseRow(row),
  ];
  // Порожня видача має ту саму таблицю, але без рядків.
  if (releases.isEmpty && page.querySelector('table.data-table') == null) {
    throw const SourceException(SourceStatus.parseError);
  }
  final next = page.querySelector('.pagination a[rel=next]');
  final button = page.querySelector('.pagination button[rel=next]');
  return SourcePage(
    releases,
    nextCursor: next == null
        ? (button == null ? null : '${number + 1}')
        : Uri.tryParse(next.attributes['href'] ?? '')?.queryParameters['page'],
  );
}

Release? _parseRow(Element row) {
  final link = row.querySelector('a.torrent-search--list__name[href]');
  final id = _torrentHref.firstMatch(link?.attributes['href'] ?? '')?[1];
  final title = link?.text.trim().replaceAll(RegExp(r'\s+'), ' ') ?? '';
  if (id == null || title.isEmpty) return null;

  String text(String name) =>
      row.querySelector('.torrent-search--list__$name')?.text.trim() ?? '';
  String? attribute(String selector, String name) =>
      row.querySelector(selector)?.attributes[name];

  final category = row.querySelector('.torrent-search--list__category');
  final titleId = _similarHref.firstMatch(
    attribute('a[href*="/torrents/similar/"]', 'href') ?? '',
  )?[1];
  final addedOn = attribute('time[datetime]', 'datetime');
  return describeRelease(
    id: id,
    source: UtpSource.sourceId,
    title: title,
    sourceUrl: utpBase.resolve('torrents/$id'),
    quality: parseQuality(text('resolution')),
    sizeBytes: parseSize(text('size')),
    seeders: int.tryParse(text('seeders')),
    addedOn: addedOn == null ? null : DateTime.tryParse(addedOn),
    titleId: titleId == null ? null : '${UtpSource.sourceId}:$titleId',
    previewUrl: _publicImage(
      attribute('img.torrent-search--list__poster-img', 'src'),
    ),
    // Назва категорії буває і текстом, і підказкою піктограми.
    kind: parseCategory(
      [
        category?.text,
        for (final e
            in category?.querySelectorAll('*') ?? const <Element>[]) ...[
          e.attributes['title'],
          e.attributes['alt'],
        ],
      ].nonNulls.join(' '),
    ),
  );
}
