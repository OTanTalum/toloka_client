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

final mazepaBase = Uri.https('www.mazepa.to', '/');

/// Мазепа (рушій TorrentPier) через сторінку tracker.php із сесією
/// користувача. Теми відкриті й гостям, а пошук — лише після входу.
class MazepaSource
    implements
        AccountSource,
        PagedLatestSource,
        ArtworkSource,
        ScreenshotSource,
        TorrentSource {
  MazepaSource(this._site, {this.pageGap = const Duration(milliseconds: 700)});

  static const sourceId = 'mazepa';

  static final _tracker = Uri(path: 'tracker.php');
  static final _loginPage = Uri(path: 'login.php');

  final SiteClient _site;

  /// Пауза між запитами тем, щоб не навантажувати сайт.
  final Duration pageGap;

  /// Адреса теми містить її назву, самого номера сайту замало.
  late final _topics = RequestQueue<ReleaseImages>(
    (address, cancel) async =>
        compute(parseMazepaTopic, await _topic(Uri.parse(address), cancel)),
    gap: pageGap,
  );

  @override
  String get id => sourceId;
  @override
  String get displayName => 'Мазепа';
  @override
  Duration get timeout => const Duration(seconds: 20);

  /// Перша сторінка — та сама форма, що й у шапці сайту. Наступні сайт
  /// віддає за адресою з номером збереженого пошуку, вона і є курсором.
  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async => compute(
    parseMazepaSearch,
    cursor == null
        ? await _site.page(
            _tracker,
            cancel,
            form: {'max': '1', 'to': '1', 'nm': query.title},
          )
        : await _site.page(_tracker.replace(query: cursor), cancel),
  );

  /// Трекер без назви у запиті показує останні роздачі.
  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async =>
      compute(parseMazepaSearch, await _site.page(_tracker, cancel));

  @override
  Future<SourcePage> latestAfter(
    String cursor, {
    required CancelSignal cancel,
  }) async => compute(
    parseMazepaSearch,
    await _site.page(_tracker.replace(query: cursor), cancel),
  );

  @override
  Future<void> login(String username, String password) async {
    await _site.clearSession();
    final cancel = CancelSignal();
    final page = await _site.request(_loginPage, cancel);
    ensureSuccess(page);
    await _site.request(
      _loginPage,
      cancel,
      form: mazepaLoginForm(responseText(page), username, password),
    );
    await verify();
  }

  @override
  Future<void> logout() => _site.clearSession();

  @override
  Future<void> verify() async => ensureMazepaSignedIn(
    html.parse(await _site.page(_tracker, CancelSignal())),
  );

  @override
  Future<TorrentData> loadTorrent(
    Release release, {
    required CancelSignal cancel,
  }) async {
    final url =
        release.torrentUrl ??
        findMazepaTorrent(
          html.parse(await _topic(release.sourceUrl, cancel)).documentElement,
        );
    if (url == null) throw const SourceException(SourceStatus.parseError);
    return _site.torrent(url, cancel);
  }

  @override
  Future<Artwork> findArtwork(
    Release release, {
    required CancelSignal cancel,
  }) async => (await _topics.get(_address(release), cancel)).artwork;

  @override
  Future<List<Screenshot>> findScreenshots(
    Release release, {
    required CancelSignal cancel,
  }) async {
    try {
      return (await _topics.get(
        _address(release),
        cancel,
        urgent: true,
      )).screenshots;
    } on SourceException {
      return const [];
    }
  }

  /// Коротку адресу viewtopic.php сайт переспрямовує на адресу з назвою,
  /// ще й на домен без www, якому SiteClient cookies не надсилає.
  Future<String> _topic(Uri address, CancelSignal cancel) async {
    if (!address.path.endsWith('viewtopic.php')) {
      return _site.page(address, cancel);
    }
    final response = await _site.request(address, cancel);
    final target = _topicHref.firstMatch(
      response.headers.value('location') ?? '',
    )?[1];
    if (target != null) return _site.page(Uri.parse(target), cancel);
    ensureSuccess(response);
    return responseText(response);
  }

  static String _address(Release release) => '${release.sourceUrl}';
}

/// Поля форми входу беруться з неї самої: сайт може додати приховані.
Map<String, String> mazepaLoginForm(
  String body,
  String username,
  String password,
) {
  Element? form = html.parse(body).querySelector('input[type=password]');
  while (form != null && form.localName != 'form') {
    form = form.parent;
  }
  if (form == null) throw const SourceException(SourceStatus.parseError);

  final fields = <String, String>{};
  final texts = <String>[];
  for (final input in form.querySelectorAll('input[name], button[name]')) {
    final name = input.attributes['name']!;
    final value = input.attributes['value'];
    switch (input.attributes['type']?.toLowerCase()) {
      case 'password':
        fields[name] = password;
      case 'hidden' || 'submit':
        fields[name] = value ?? '';
      case 'checkbox':
        fields[name] = value ?? 'on';
      case null || 'text' || 'email':
        texts.add(name);
    }
  }
  // Друге текстове поле — код із картинки після кількох невдалих спроб.
  if (texts.length > 1) throw const SourceException(SourceStatus.blocked);
  if (texts.isEmpty) throw const SourceException(SourceStatus.parseError);
  return {...fields, texts.single: username};
}

/// Гість бачить у шапці кожної сторінки посилання на реєстрацію.
void ensureMazepaSignedIn(Document page) {
  if (page.querySelector('#register_link, input[type=password]') != null) {
    throw const SourceException(SourceStatus.authRequired);
  }
}

final _topicHref = RegExp(
  r'^(?:https://(?:www\.)?mazepa\.to(?::443)?)?\.?/?'
  r'(topic-[^/?#]*-t=([1-9]\d{0,9})\.html|viewtopic\.php\?t=([1-9]\d{0,9}))'
  r'(?:[&#].*)?$',
);
final _downloadHref = RegExp(
  r'^(?:https://(?:www\.)?mazepa\.to)?\.?/?(dl\.php\?id=\d+)$',
);
final _nothingFound = RegExp('не знайдено', caseSensitive: false);

SourcePage parseMazepaSearch(String body) {
  final page = html.parse(body);
  ensureMazepaSignedIn(page);
  final releases = <String, Release>{};
  for (final row in page.querySelectorAll('tr')) {
    // Таблиці верстки містять інші рядки, потрібен лише найглибший.
    if (row.querySelector('tr') != null) continue;
    final release = _parseRow(row);
    if (release != null) releases[release.id] ??= release;
  }
  if (releases.isEmpty && !_nothingFound.hasMatch(page.body?.text ?? '')) {
    throw const SourceException(SourceStatus.parseError);
  }
  return SourcePage(releases.values.toList(), nextCursor: _nextPage(page));
}

Release? _parseRow(Element row) {
  for (final link in row.querySelectorAll('a[href]')) {
    final match = _topicHref.firstMatch(link.attributes['href']!.trim());
    final title = link.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (match == null || title.isEmpty) continue;

    final cells = row.children.where((c) => c.localName == 'td').toList();
    final others = cells.where((c) => !c.contains(link)).toList();
    final thumbnail = row
        .querySelector('img[src*="data/thumbnails/"]')
        ?.attributes['src'];
    return describeRelease(
      id: match[2] ?? match[3]!,
      source: MazepaSource.sourceId,
      title: title,
      sourceUrl: mazepaBase.resolve(match[1]!),
      torrentUrl: findMazepaTorrent(row),
      sizeBytes: others.map((c) => parseSize(_shown(c))).nonNulls.firstOrNull,
      seeders: _seeders(row),
      addedOn: others.reversed.map(_date).nonNulls.firstOrNull,
      previewUrl: imageUrl(thumbnail, base: mazepaBase),
      kind: parseCategory(
        [for (final a in row.querySelectorAll('a[href*="f="]')) a.text]
            .join(' '),
      ),
    );
  }
  return null;
}

/// Текст клітинки без прихованого числа, яке інакше злилося б із видимим.
String _shown(Element cell) => [
  for (final node in cell.nodes)
    if (node is! Element || node.localName != 'u') node.text ?? '',
].join(' ');

/// Клас seedmed має й посилання на торент, тому потрібна саме клітинка.
/// Перед видимим числом у ній буває приховане, для сортування.
int? _seeders(Element row) {
  final cell = row.querySelector('td.seedmed') ?? row.querySelector('.seed');
  return int.tryParse((cell?.querySelector('b') ?? cell)?.text.trim() ?? '');
}

const _months = [
  'січ', 'лют', 'бер', 'кві', 'тра', 'чер', //
  'лип', 'сер', 'вер', 'жов', 'лис', 'гру',
];
final _namedDate = RegExp(
  r'(\d{1,2})-(\p{L}{3})\p{L}*-(\d{4}|\d{2})',
  unicode: true,
);
final _isoDate = RegExp(r'(\d{4})-(\d{2})-(\d{2})');

/// «24-Гру-26», «2026-12-24» або прихований час Unix для сортування.
DateTime? _date(Element cell) {
  final hidden = int.tryParse(cell.querySelector('u')?.text.trim() ?? '');
  // Розмір у байтах буває більшим, а лічильники — меншими за час Unix.
  if (hidden != null &&
      hidden > 1000000000 &&
      hidden < 4000000000 &&
      parseSize(_shown(cell)) == null) {
    return DateTime.fromMillisecondsSinceEpoch(hidden * 1000);
  }
  final iso = _isoDate.firstMatch(cell.text);
  if (iso != null) return DateTime.tryParse(iso[0]!);
  final named = _namedDate.firstMatch(cell.text);
  if (named == null) return null;
  final month = _months.indexOf(named[2]!.toLowerCase()) + 1;
  if (month == 0) return null;
  final year = int.parse(named[3]!);
  return DateTime.utc(
    year < 100 ? 2000 + year : year,
    month,
    int.parse(named[1]!),
  );
}

/// Параметри наступної сторінки: найменше зміщення, більше за поточне.
String? _nextPage(Document page) {
  int start(Uri uri) => int.tryParse(uri.queryParameters['start'] ?? '') ?? 0;
  for (final link in page.querySelectorAll('a[href*="start="]')) {
    // Стрілку «Наступ.» сайт показує всюди, крім останньої сторінки.
    if (!link.text.trim().toLowerCase().startsWith('наступ')) continue;
    final uri = Uri.tryParse(link.attributes['href']!);
    if (uri != null && uri.path.endsWith('tracker.php') && start(uri) > 0) {
      return uri.query;
    }
  }
  return null;
}

/// Magnet або посилання на .torrent у рядку пошуку чи на сторінці теми.
Uri? findMazepaTorrent(Element? element) {
  final links = [
    for (final a in element?.querySelectorAll('a[href]') ?? const <Element>[])
      a.attributes['href']!.trim(),
  ];
  final magnet = links.where((h) => h.startsWith('magnet:?')).firstOrNull;
  if (magnet != null) return Uri.tryParse(magnet);
  final file = links.map(_downloadHref.firstMatch).nonNulls.firstOrNull;
  return file == null ? null : mazepaBase.resolve(file[1]!);
}

/// Постер і скріншоти першого повідомлення теми.
ReleaseImages parseMazepaTopic(String body) {
  final post = html.parse(body).querySelector('.post_body');
  if (post == null) return (artwork: noArtwork, screenshots: const []);
  // Справжні img — рейтинги й кнопки. Зображення опису сайт записує як
  // <var class="postImg" title="адреса">, а вставляє їх уже скрипт.
  for (final image in post.querySelectorAll('img')) {
    image.remove();
  }
  Element? aligned;
  for (final image in post.querySelectorAll('var.postImg[title]')) {
    final shown = Element.tag('img')
      ..attributes['src'] = image.attributes['title']!;
    if (image.classes.contains('postImgAligned')) aligned ??= shown;
    image.replaceWith(shown);
  }
  final images = descriptionImages(post, base: mazepaBase);
  final poster =
      imageUrl(aligned?.attributes['src'], base: mazepaBase) ??
      images.firstOrNull?.thumbnail;
  final screenshots = [
    for (final image in images)
      if (image.thumbnail != poster) image,
  ];
  return (
    artwork: (poster: poster, wide: screenshots.firstOrNull?.full),
    screenshots: screenshots,
  );
}
