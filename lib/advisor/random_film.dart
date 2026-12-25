import 'dart:math';

import '../search/models.dart';
import '../search/title_group.dart';
import '../sources/availability.dart';
import '../sources/release_source.dart';
import '../sources/tmdb.dart';

/// Настрій для випадкового вибору. Жанри фільмів і серіалів у TMDB різні,
/// а жахів і мелодрам серед серіалів немає зовсім, тож там діє ключове слово.
enum Mood {
  laugh('Посміятися', films: {35}, series: {35}),
  thrill('Полоскотати нерви', films: {53}, series: {80, 9648}),
  fright('Злякатися', films: {27}, seriesKeyword: 315058),
  love('Про кохання', films: {10749}, seriesKeyword: 9840),
  family('З родиною', films: {10751}, series: {10751}),
  action('Екшн і пригоди', films: {28, 12}, series: {10759}),
  otherWorld('В інший світ', films: {878, 14}, series: {10765}),
  think('Замислитися', films: {18}, series: {18});

  const Mood(
    this.label, {
    required this.films,
    this.series = const {},
    this.seriesKeyword,
  });

  final String label;
  final Set<int> films;
  final Set<int> series;
  final int? seriesKeyword;

  Set<int> _genres(TitleKind kind) => kind == TitleKind.film ? films : series;

  int? _keyword(TitleKind kind) =>
      kind == TitleKind.series ? seriesKeyword : null;

  /// Умови для `discover`: досить одного з жанрів.
  Map<String, String> parameters(TitleKind kind) => {
    if (_genres(kind) case final genres when genres.isNotEmpty)
      'with_genres': genres.join('|'),
    if (_keyword(kind) case final keyword?) 'with_keywords': '$keyword',
  };

  bool matches(CatalogFacts facts, TitleKind kind) =>
      _genres(kind).any(facts.genres.contains) ||
      facts.keywords.contains(_keyword(kind));
}

/// [title] — null, якщо фільм узято з новинок без каталогу.
typedef RandomPick = ({TitleGroup group, TmdbTitle? title});

/// Вибирає навмання фільм чи серіал, який зараз роздають щонайменше
/// [minSeeders] людей на одному з трекерів.
class RandomPicker {
  RandomPicker(this._tmdb, this._finder, {Random? random})
    : _random = random ?? Random();

  static const minSeeders = 10;

  /// Скільки назв перевіряти на трекерах за один раз.
  static const attempts = 6;

  /// Маловідоме рідко роздають десятеро, і перевірки були б марними.
  static const _minVotes = {TitleKind.film: 1000, TitleKind.series: 300};

  /// Новини, реаліті та ток-шоу.
  static const _shows = {10763, 10764, 10767};

  final Tmdb? _tmdb;
  final AvailabilityFinder _finder;
  final Random _random;

  /// Що вже випадало або не підійшло, щоб не повторюватися.
  final _seen = <Object>{};

  /// null — нічого не знайшлося. [latest] — уже завантажені новинки, з яких
  /// вибір іде, коли серед перевірених назв каталогу нічого не роздають.
  Future<RandomPick?> pick({
    TitleKind? kind,
    Mood? mood,
    List<TitleGroup> latest = const [],
    required CancelSignal cancel,
  }) async {
    SourceException? failure;
    try {
      final titles = await _titles(kind, mood, cancel);
      for (final title in titles.take(attempts)) {
        if (cancel.isCancelled) return null;
        try {
          final group = await _finder.findSeeded(
            title,
            minSeeders: minSeeders,
            cancel: cancel,
          );
          _seen.add((title.kind, title.id));
          if (group != null) {
            _seen.addAll(group.keys);
            return (group: group, title: title);
          }
        } on SourceException catch (e) {
          failure = e;
          // Наступна назва отримала б ту саму відповідь.
          if (_hopeless(e)) break;
        }
      }
    } on SourceException catch (e) {
      failure = e;
    }
    if (cancel.isCancelled) return null;
    if (failure == null || !_hopeless(failure)) {
      final found = await _fromLatest(latest, kind, mood, cancel);
      if (found != null || cancel.isCancelled) return found;
    }
    // Можливо, усе підхоже вже випадало: наступний раз почнеться спочатку.
    _seen.clear();
    if (failure != null) throw failure;
    return null;
  }

  static bool _hopeless(SourceException e) =>
      e.status == SourceStatus.offline || e.status == SourceStatus.authRequired;

  Future<List<TmdbTitle>> _titles(
    TitleKind? kind,
    Mood? mood,
    CancelSignal cancel,
  ) async {
    final tmdb = _tmdb;
    if (tmdb == null) return const [];
    final lists = await Future.wait([
      for (final k in kind == null ? TitleKind.values : [kind])
        tmdb.randomTitles(
          k,
          {
            'sort_by': 'vote_count.desc',
            'vote_count.gte': '${_minVotes[k]}',
            ...?mood?.parameters(k),
          },
          random: _random,
          cancel: cancel,
        ),
    ]);
    return [
      for (final title in lists.expand((list) => list))
        if (!_seen.contains((title.kind, title.id)) &&
            !title.genres.any(_shows.contains))
          title,
    ]..shuffle(_random);
  }

  Future<RandomPick?> _fromLatest(
    List<TitleGroup> latest,
    TitleKind? kind,
    Mood? mood,
    CancelSignal cancel,
  ) async {
    final groups = [
      for (final group in latest)
        if ((kind == null || group.kind == kind) &&
            group.hasSeeders(minSeeders) &&
            !group.keys.any(_seen.contains))
          group,
    ]..shuffle(_random);
    for (final group in groups) {
      if (cancel.isCancelled) return null;
      if (mood != null) {
        try {
          final facts = await _tmdb?.findFacts(
            group,
            keywords: mood._keyword(group.kind) != null,
            cancel: cancel,
          );
          if (facts == null || !mood.matches(facts, group.kind)) continue;
        } on SourceException {
          // Без каталогу настрою не дізнатися.
          return null;
        }
      }
      _seen.addAll(group.keys);
      return (group: group, title: null);
    }
    return null;
  }
}
