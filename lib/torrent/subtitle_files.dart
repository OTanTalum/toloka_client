import 'dart:convert';
import 'dart:typed_data';

import '../storage/subtitle_settings.dart';
import 'episodes.dart';
import 'torrent_player.dart';

/// Окремий файл субтитрів, готовий для плеєра.
class SubtitleFile {
  const SubtitleFile({required this.text, this.title, this.language});

  final String text;
  final String? title;
  final String? language;
}

/// Скільки файлів додавати до одного відео.
const _limit = 20;

final _seasonEpisode = RegExp(
  r'(?<![a-zа-яіїєґ\d])(?:s(?=\d+[ ._-]*e)|(?=\d+x))(\d{1,2})[ ._-]*[ex](\d{1,3})(?!\d)',
  caseSensitive: false,
);
final _brackets = RegExp(r'\[[^\]]*\]|\([^)]*\)');
final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _digits = RegExp(r'^\d+$');

const _genericFolders = {
  'sub',
  'subs',
  'subtitle',
  'subtitles',
  'srt',
  'ass',
  'субтитри',
};

/// Позначки виду, після яких код мови вже не останній.
const _kinds = {'forced', 'full', 'sdh', 'cc', 'hi', 'форсовані', 'повні'};

/// Коди з двох літер, які в назвах майже завжди є чимось іншим.
const _ambiguous = {'hi', 'he', 'is', 'it', 'no', 'id', 'ms', 'et', 'el'};

const _languageWords = {
  'ua': 'uk',
  'укр': 'uk',
  'українські': 'uk',
  'українська': 'uk',
  'ukrainian': 'uk',
  'англ': 'en',
  'англійські': 'en',
  'англійська': 'en',
  'english': 'en',
  'polish': 'pl',
  'german': 'de',
  'french': 'fr',
  'spanish': 'es',
  'italian': 'it',
  'portuguese': 'pt',
  'dutch': 'nl',
  'czech': 'cs',
  'slovak': 'sk',
  'romanian': 'ro',
  'hungarian': 'hu',
  'bulgarian': 'bg',
  'croatian': 'hr',
  'serbian': 'sr',
  'slovenian': 'sl',
  'greek': 'el',
  'turkish': 'tr',
  'lithuanian': 'lt',
  'latvian': 'lv',
  'estonian': 'et',
  'finnish': 'fi',
  'swedish': 'sv',
  'norwegian': 'no',
  'danish': 'da',
  'icelandic': 'is',
  'russian': 'ru',
  'japanese': 'ja',
  'korean': 'ko',
  'chinese': 'zh',
  'arabic': 'ar',
  'hebrew': 'he',
  'hindi': 'hi',
  'thai': 'th',
  'vietnamese': 'vi',
  'indonesian': 'id',
  'malay': 'ms',
};

/// Файли субтитрів до [video]: українські, англійські, далі решта.
List<TorrentFile> subtitlesFor(
  TorrentVideo video,
  List<TorrentVideo> videos,
  List<TorrentFile> subtitles,
) {
  final main = mainVideos(videos);
  final single = main.length == 1 && main.single.index == video.index;
  bool belongs(TorrentFile file) {
    // У папках сезонів назви повторюються: ближча папка важливіша.
    var best = -1;
    TorrentVideo? owner;
    for (final v in videos) {
      if (!_sameName(v, file)) continue;
      final common = _commonFolders(v.path, file.path);
      if (common > best || (common == best && v.index == video.index)) {
        best = common;
        owner = v;
      }
    }
    return owner == null ? single : owner.index == video.index;
  }

  int order(TorrentFile file) =>
      switch (describeSubtitles(file, video).language) {
        'uk' => 0,
        'en' => 1,
        _ => 2,
      };
  final found =
      [
        for (final file in subtitles)
          if (belongs(file)) (order: order(file), file: file),
      ]..sort((a, b) {
        final byLanguage = a.order.compareTo(b.order);
        return byLanguage != 0 ? byLanguage : compareEpisodes(a.file, b.file);
      });
  return [for (final f in found.take(_limit)) f.file];
}

/// Назва файлу або однієї з його папок указує на це відео.
bool _sameName(TorrentVideo video, TorrentFile file) {
  final stem = _stem(video.name);
  final words = _words(stem.replaceAll(_brackets, ' '));
  final exact = _words(stem);
  final episode = _episode(stem);
  for (final part in [_stem(file.name), ..._folders(file.path)]) {
    if (_startsWith(_words(part), exact)) return true;
    if (_startsWith(_words(part.replaceAll(_brackets, ' ')), words)) {
      return true;
    }
    if (episode != null && _episode(part) == episode) return true;
  }
  return false;
}

(int, int)? _episode(String name) {
  final match = _seasonEpisode.firstMatch(name);
  return match == null ? null : (int.parse(match[1]!), int.parse(match[2]!));
}

bool _startsWith(List<String> words, List<String> prefix) {
  if (prefix.isEmpty || words.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (words[i].toLowerCase() != prefix[i].toLowerCase()) return false;
  }
  return true;
}

int _commonFolders(String a, String b) {
  final left = _folders(a);
  final right = _folders(b);
  var count = 0;
  while (count < left.length &&
      count < right.length &&
      left[count] == right[count]) {
    count++;
  }
  return count;
}

List<String> _folders(String path) => path.split('/')..removeLast();

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? name : name.substring(0, dot);
}

List<String> _words(String text) => [
  for (final word in text.split(_separators))
    if (word.isNotEmpty) word,
];

/// Мова й назва доріжки за тим, чим шлях [file] відрізняється від [video].
({String? language, String? title}) describeSubtitles(
  TorrentFile file,
  TorrentVideo video,
) {
  final known = {
    for (final part in [..._folders(video.path), _stem(video.name)])
      for (final word in _words(part)) word.toLowerCase(),
  };
  String? language;
  final title = <String>[];
  // Спершу назва файлу: вона точніша за папку.
  for (final part in [_stem(file.name), ..._folders(file.path).reversed]) {
    final words = [
      for (final word in _words(part))
        if (!known.contains(word.toLowerCase()) &&
            !_genericFolders.contains(word.toLowerCase()) &&
            !_digits.hasMatch(word))
          word,
    ];
    final rest = <String>[];
    var last = true;
    for (final word in words.reversed) {
      final lower = word.toLowerCase();
      final code = language == null ? _language(lower, last: last) : null;
      if (code != null) {
        language = code;
      } else {
        rest.insert(0, word);
      }
      if (!_kinds.contains(lower)) last = false;
    }
    title.addAll(rest);
  }
  return (language: language, title: title.isEmpty ? null : title.join(' '));
}

String? _language(String word, {required bool last}) {
  if (_languageWords[word] case final code?) return code;
  if (word.length == 3) return knownLanguage(word);
  // «de» чи «es» посеред назви — зазвичай слово, а не мова.
  return word.length == 2 && last && !_ambiguous.contains(word)
      ? knownLanguage(word)
      : null;
}

SubtitleFile readSubtitles(
  TorrentFile file,
  TorrentVideo video,
  Uint8List bytes,
) {
  final (:language, :title) = describeSubtitles(file, video);
  final text = decodeSubtitles(bytes, language: language);
  // Слово з назви може збігтися з кодом мови, а літери не помиляються.
  final detected = _cyrillic.contains(language) ? null : _detectLanguage(text);
  return SubtitleFile(text: text, title: title, language: detected ?? language);
}

/// UTF-8 або UTF-16, а для старих файлів — кодування Windows.
String decodeSubtitles(Uint8List bytes, {String? language}) {
  if (bytes.length >= 2) {
    final little = bytes[0] == 0xFF && bytes[1] == 0xFE;
    if (little || (bytes[0] == 0xFE && bytes[1] == 0xFF)) {
      final data = ByteData.sublistView(bytes);
      final endian = little ? Endian.little : Endian.big;
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2) data.getUint16(i, endian),
      ]);
    }
  }
  try {
    // Позначку порядку байтів utf8 прибирає сам.
    return utf8.decode(bytes);
  } on FormatException {
    final table = _isCyrillic(bytes)
        ? _windows1251
        : _centralEuropean.contains(language)
        ? _windows1250
        : _windows1252;
    return String.fromCharCodes([
      for (final byte in bytes)
        byte < 0x80 ? byte : table.codeUnitAt(byte - 0x80),
    ]);
  }
}

/// У кирилиці Windows літери — це байти від 0xC0, і їх більшість.
bool _isCyrillic(Uint8List bytes) {
  var high = 0;
  var latin = 0;
  for (final byte in bytes) {
    if (byte >= 0xC0) high++;
    if ((byte | 0x20) >= 0x61 && (byte | 0x20) <= 0x7A) latin++;
  }
  return high > latin;
}

/// Українську й російську розрізняють літери, яких немає в іншій.
String? _detectLanguage(String text) {
  final ukrainian = RegExp('[іїєґІЇЄҐ]').allMatches(text).length;
  final russian = RegExp('[ыэъёЫЭЪЁ]').allMatches(text).length;
  if (ukrainian == russian) return null;
  return ukrainian > russian ? 'uk' : 'ru';
}

const _cyrillic = {'uk', 'ru', 'bg', 'sr'};
const _centralEuropean = {'pl', 'cs', 'sk', 'hu', 'hr', 'sl', 'ro'};

const _windows1251 =
    'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—\uFFFD™љ›њќћџ'
    '\u00A0ЎўЈ¤Ґ¦§Ё©Є«¬\u00AD®Ї°±Ііґµ¶·ё№є»јЅѕї'
    'АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ'
    'абвгдежзийклмнопрстуфхцчшщъыьэюя';
const _windows1250 =
    '€\uFFFD‚\uFFFD„…†‡\uFFFD‰Š‹ŚŤŽŹ\uFFFD‘’“”•–—\uFFFD™š›śťžź'
    '\u00A0ˇ˘Ł¤Ą¦§¨©Ş«¬\u00AD®Ż°±˛ł´µ¶·¸ąş»Ľ˝ľż'
    'ŔÁÂĂÄĹĆÇČÉĘËĚÍÎĎĐŃŇÓÔŐÖ×ŘŮÚŰÜÝŢß'
    'ŕáâăäĺćçčéęëěíîďđńňóôőö÷řůúűüýţ˙';
const _windows1252 =
    '€\uFFFD‚ƒ„…†‡ˆ‰Š‹Œ\uFFFDŽ\uFFFD\uFFFD‘’“”•–—˜™š›œ\uFFFDžŸ'
    '\u00A0¡¢£¤¥¦§¨©ª«¬\u00AD®¯°±²³´µ¶·¸¹º»¼½¾¿'
    'ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖ×ØÙÚÛÜÝÞß'
    'àáâãäåæçèéêëìíîïðñòóôõö÷øùúûüýþÿ';
