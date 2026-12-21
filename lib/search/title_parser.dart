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

int? parseYear(String title) {
  final match = _bracketYear.firstMatch(title) ?? _anyYear.firstMatch(title);
  return match == null ? null : int.parse(match[0]!);
}

Quality? parseQuality(String text) {
  final lower = text.toLowerCase();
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
  final match = _seasons.firstMatch(title.toLowerCase());
  if (match == null) return null;
  final first = int.parse(match[1]!);
  return (first: first, last: int.parse(match[2] ?? match[1]!));
}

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
);
