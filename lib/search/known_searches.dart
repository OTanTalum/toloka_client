import 'matching.dart';
import 'models.dart';

/// Повні відповіді трекерів за останню годину.
///
/// Трекер шукає роздачі, у назві яких є всі слова запиту. Тому коли на «дюна»
/// показано все, відповідь на «Дюна Частина друга» вже є серед показаного,
/// і питати сайт знову не треба.
class KnownSearches {
  KnownSearches({this._now = DateTime.now});

  static const maxAge = Duration(hours: 1);
  static const _limit = 40;

  /// Довшу видачу сайт міг обрізати сам, нічого про це не сказавши.
  static const _longest = 200;

  /// Розділовий знак сайт міг шукати буквально.
  static final _plain = RegExp(r'^[\p{L}\p{N} ]+$', unicode: true);

  final DateTime Function() _now;

  /// Від найдавнішої.
  final _known = <_Known>[];

  void add(String source, String title, List<Release> releases) {
    final words = tokenize(title).toSet();
    if (words.isEmpty ||
        releases.length > _longest ||
        !_plain.hasMatch(title)) {
      return;
    }
    _known
      ..removeWhere(
        (k) =>
            k.source == source &&
            k.words.length == words.length &&
            k.words.containsAll(words),
      )
      ..add((source: source, words: words, releases: releases, at: _now()));
    if (_known.length > _limit) _known.removeAt(0);
  }

  /// Роздачі, серед яких є всі відповіді [source] на [query];
  /// null — сайт про це ще не питали.
  List<Release>? find(String source, String query) {
    final words = tokenize(query).toSet();
    return _known.reversed
        .where(
          (k) =>
              k.source == source &&
              _now().difference(k.at) < maxAge &&
              words.containsAll(k.words),
        )
        .firstOrNull
        ?.releases;
  }

  /// Наступний [find] для [query] нічого не знатиме.
  void forget(String query) {
    final words = tokenize(query).toSet();
    _known.removeWhere((k) => words.containsAll(k.words));
  }
}

typedef _Known = ({
  String source,
  Set<String> words,
  List<Release> releases,
  DateTime at,
});
