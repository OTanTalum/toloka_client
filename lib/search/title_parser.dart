import 'models.dart';

// Правила перенесено з toloka_mcp/search/releases.py (коміт 87787d3).
// У Dart \b розуміє лише латиницю, тому межі слів описано явно.
const _before = r'(?<![\p{L}\p{N}_])';
const _after = r'(?![\p{L}\p{N}_])';

RegExp _rx(String pattern) => RegExp(pattern, unicode: true);
RegExp _word(String pattern) => _rx('$_before(?:$pattern)$_after');

final _bracketYear = _rx(r'(?<=[(\[])(?:19|20)\d{2}(?=[)\]])');
final _anyYear = _word(r'(?:19|20)\d{2}');

/// Явна роздільність важливіша за позначку джерела:
/// «UHD-BDRip 1080p» — це 1080p, стиснуте з 4K-диска.
final _qualities = [
  (Quality.uhd4k, _word('2160[pi]?')),
  (Quality.fullHd1080, _word('1080p?')),
  (Quality.hd720, _word('720p?')),
  (Quality.sd, _word('480p|576p')),
  (Quality.uhd4k, _word('4k|uhd')),
  (Quality.sd, _word('dvdrip')),
];

final _subtitles = _word('subs?|субтитри');
final _ukrainian = _rx(
  r'(?<![a-zа-яіїєґ])(?:\d+x)?(?:ukr|укр|українськ\p{L}*)' + _after,
);
final _dub = _word(
  r'(?:ukr|укр|український)\s*[(\[]?(?:dub|дубляж)|дубляж\s+українською',
);

final _seasons = _rx(
  '$_before(?:сезони?\\s*[:№]?\\s*|season\\s*|s)'
  r'(\d{1,2})(?:\s*[-–]\s*s?(\d{1,2}))?'
  '(?:(?=e\\d)|$_after)',
);

final _seriesTitle = _word(
  r'(?:міні|теле|мульт|аніме)?[- ]?серіал|(?:tv|mini)[- ]?series|серії|серій|'
  r'(?:s\d{1,2})?e\d{1,5}|\d{1,3}\s*(?:з|із|из)\s*\d{1,3}',
);
final _seriesCategory = _rx(r'серіал|сериал|series|(?<!\p{L})tv(?!\p{L})');

/// Серіал за словами або номерами серій у назві. null — ознак немає.
TitleKind? parseKind(String title) =>
    _seriesTitle.hasMatch(title.toLowerCase()) ? TitleKind.series : null;

/// Те саме за назвою розділу сайту. Спільний розділ «Фільми та серіали»
/// нічого не доводить.
TitleKind? parseCategory(String name) {
  final lower = name.toLowerCase();
  return _seriesCategory.hasMatch(lower) &&
          !_rx(r'(?<!\p{L})(?:фільм|movie)').hasMatch(lower)
      ? TitleKind.series
      : null;
}

/// Порядок слів навпаки: «2 сезон», «1-3 сезони».
final _numberedSeasons = _rx(
  '$_before(\\d{1,2})(?:\\s*[-–]\\s*(\\d{1,2}))?(?:\\s*-?\\s*(?:й|ий))?'
  '\\s*сезони?$_after',
);
final _episodes = _word(
  r'(?:s\d{1,2})?e\d{1,5}|(?:серії|серія|епізоди?)\s*\d{1,3}|'
  r'\d{1,3}(?:\s*[-–]\s*\d{1,3})?\s*(?:серія|серії|серій)',
);

int? parseYear(String title) {
  final match = _bracketYear.firstMatch(title) ?? _anyYear.firstMatch(title);
  return match == null ? null : int.parse(match[0]!);
}

Quality? parseQuality(String text) {
  // У «1080р» буває й українська літера.
  final lower = text.toLowerCase().replaceAll(RegExp(r'(?<=\d)р'), 'p');
  for (final (quality, pattern) in _qualities) {
    if (pattern.hasMatch(lower)) return quality;
  }
  return null;
}

Ukrainian? parseUkrainian(String title) {
  final text = title.toLowerCase();
  final split = _subtitles.firstMatch(text);
  final audio = split == null ? text : text.substring(0, split.start);
  if (_ukrainian.hasMatch(audio)) {
    return _dub.hasMatch(audio) ? Ukrainian.dub : Ukrainian.audio;
  }
  final hasSubtitles =
      split != null && _ukrainian.hasMatch(text.substring(split.end));
  return hasSubtitles ? Ukrainian.subtitles : null;
}

Seasons? parseSeasons(String title) {
  final lower = title.toLowerCase();
  final match =
      _seasons.firstMatch(lower) ?? _numberedSeasons.firstMatch(lower);
  if (match == null) return null;
  final first = int.parse(match[1]!);
  return (first: first, last: int.parse(match[2] ?? match[1]!));
}

final _nameEnd = [
  _rx(r'[(\[](?:19|20)\d{2}(?:\s*[-–]\s*(?:19|20)?\d{2,4})?[)\]]'),
  _anyYear,
  _word(
    r'(?:2160|1080|720|576|480)[piр]?|4k|uhd|(?:bd|web|dvd|hd)-?(?:rip|remux|dl)',
  ),
];

/// Утопія пише іншу назву через AKA: «Jaguar AKA Le jaguar».
final _nameSeparator = RegExp(r'\s*[/|]\s*|\s+(?:AKA|aka|a\.k\.a\.)\s+');
final _brackets = _rx(r'[(\[][^)\]]*[)\]]');
final _nameEdges = _rx(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}!?.]+$');

/// Назви фільму без року, сезону та якості: «Дюна / Dune (2021) 1080p» —
/// це [Дюна, Dune]. Якщо нічого не розпізнано, повертає весь заголовок.
List<String> parseNames(String title) {
  // «Dune.2021.1080p» записують крапками замість пробілів.
  var head = title.contains(' ')
      ? title
      : title.replaceAll(RegExp('[._]'), ' ');
  for (final pattern in _nameEnd) {
    // Число на самому початку — це назва: «1917», «2012».
    final end = pattern.allMatches(head).where((m) => m.start > 0).firstOrNull;
    if (end != null) {
      head = head.substring(0, end.start);
      break;
    }
  }
  final names = {
    for (final part in head.replaceAll(_brackets, ' ').split(_nameSeparator))
      _withoutSeasons(part)
          .replaceAll(_nameEdges, '')
          .replaceAll(RegExp(r'\s+'), ' '),
  }..remove('');
  return names.isEmpty ? [title] : names.toList();
}

String _withoutSeasons(String name) {
  // Вирази розраховані на нижній регістр, довжина рядка не змінюється.
  final lower = name.toLowerCase();
  var end = name.length;
  for (final pattern in [_seasons, _numberedSeasons, _episodes]) {
    final start = pattern.firstMatch(lower)?.start ?? 0;
    if (start > 0 && start < end) end = start;
  }
  return name.substring(0, end);
}

final _videoSource = _word(
  r'(?:bd|br|web|dvd|hd|tv|sat)-?(?:rip|remux|dl)|blu-?ray|remux|hdtv|dvd[59]?',
);

/// Джерела, де є лише фільми, а якості в назві немає.
const _filmsOnly = {'archive', 'mybit', 'uakino', 'yts'};

/// Трекери мають і книжки, музику та ігри з тими самими назвами.
bool isVideo(Release release) =>
    _filmsOnly.contains(release.source) ||
    release.source.startsWith('index_') ||
    release.source.startsWith('jackett_') ||
    release.quality != null ||
    _videoSource.hasMatch(release.title.toLowerCase());

/// Створює реліз, доповнюючи його полями, розпізнаними з назви.
/// Рік і якість, які джерело передало явно, мають перевагу.
Release describeRelease({
  required String id,
  required String source,
  required String title,
  required Uri sourceUrl,
  int? year,
  Quality? quality,
  int? sizeBytes,
  int? seeders,
  DateTime? addedOn,
  Uri? previewUrl,
  Uri? torrentUrl,
  String? titleId,
  TitleKind? kind,
}) => Release(
  id: id,
  source: source,
  title: title,
  sourceUrl: sourceUrl,
  year: year ?? parseYear(title),
  seasons: parseSeasons(title),
  quality: quality ?? parseQuality(title),
  ukrainian: parseUkrainian(title),
  sizeBytes: sizeBytes,
  seeders: seeders,
  addedOn: addedOn,
  previewUrl: previewUrl,
  torrentUrl: torrentUrl,
  titleId: titleId,
  kind: kind ?? parseKind(title),
);
