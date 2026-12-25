import 'dart:math';

import '../search/models.dart';
import '../sources/catalog.dart';
import '../sources/release_source.dart';
import '../sources/tmdb.dart';
import 'film_traits.dart';
import 'similarity.dart';

/// Крок підбору. [matches] є лише в останнього.
typedef AdvisorStep = ({
  TasteProfile profile,
  int compared,
  int total,
  List<FilmMatch>? matches,
});

/// Шукає фільми й серіали, схожі на вибрані.
///
/// Списки TMDB не мають ключових слів і режисерів, тому спершу за жанрами
/// відбираються найближчі кандидати, а повні дані беруться лише для них.
class FilmAdvisor {
  const FilmAdvisor(this._tmdb);

  static const maxPicks = 5;

  /// Окремо фільмів і серіалів. Кожен кандидат — один запит до TMDB.
  static const _candidates = 45;
  static const _atOnce = 12;
  static const _minRuntime = 60;

  /// Новини, реаліті та ток-шоу.
  static const _shows = {10763, 10764, 10767};

  final Tmdb _tmdb;

  /// Збій передає [SourceException]. Незавантажені кандидати пропускаються,
  /// якщо вдалося завантажити хоча б один.
  Stream<AdvisorStep> recommend(
    List<TmdbTitle> picks, {
    required CancelSignal cancel,
  }) async* {
    final films = [
      for (final pick in picks) await _tmdb.filmTraits(pick, cancel: cancel),
    ];
    final profile = TasteProfile(films);
    yield (
      profile: profile,
      compared: 0,
      total: _candidates * TitleKind.values.length,
      matches: null,
    );

    final candidates = [
      for (final kind in TitleKind.values)
        ...await _findCandidates(films, kind, cancel),
    ];
    final loaded = <FilmTraits>[];
    SourceException? failure;
    var compared = 0;
    for (final group in _slices(candidates)) {
      if (cancel.isCancelled) return;
      await Future.wait([
        for (final candidate in group)
          () async {
            try {
              loaded.add(
                await _tmdb.filmTraits(candidate.title, cancel: cancel),
              );
            } on SourceException catch (e) {
              failure = e;
            }
          }(),
      ]);
      compared += group.length;
      yield (
        profile: profile,
        compared: compared,
        total: candidates.length,
        matches: null,
      );
    }
    if (loaded.isEmpty && failure != null) throw failure!;
    yield (
      profile: profile,
      compared: candidates.length,
      total: candidates.length,
      matches: compareFilms(films, [
        // Рекомендації TMDB бувають і короткометражками.
        for (final film in loaded)
          if ((film.runtime ?? _minRuntime) >= _minRuntime) film,
      ]),
    );
  }

  Future<List<FilmCandidate>> _findCandidates(
    List<FilmTraits> films,
    TitleKind kind,
    CancelSignal cancel,
  ) async {
    final found = <int, FilmCandidate>{};
    // У скількох списках є фільм: що більше, то ймовірніше він схожий.
    final hits = <int, double>{};
    SourceException? failure;
    final picked = {
      for (final film in films)
        if (film.title.kind == kind) film.title.id,
    };
    final now = DateTime.now().year;

    Future<void> add(double weight, Future<List<FilmCandidate>> list) async {
      try {
        for (final film in await list) {
          final (:title, :votes, :language) = film;
          final year = title.year;
          if (picked.contains(title.id) ||
              votes < _minVotes(kind, language) ||
              title.genres.any(_shows.contains) ||
              year == null ||
              year > now) {
            continue;
          }
          found[title.id] = film;
          hits[title.id] = (hits[title.id] ?? 0) + weight;
        }
      } on SourceException catch (e) {
        failure = e;
      }
    }

    Set<int> genresOf(FilmTraits film) => {
      for (final id in film.genres.keys)
        ...matchingGenres(id, from: film.title.kind, to: kind),
    };

    for (final film in films) {
      if (film.title.kind == kind) {
        await add(2, _tmdb.similarFilms(film.title, cancel: cancel));
      }
    }

    String any(Iterable<int> ids) => ids.join('|');
    final genres = frequentIds(films.map(genresOf)).take(3);
    final keywords = frequentIds(
      films.map((f) => [...f.keywords.keys, ...f.moods.keys]),
    );
    final shared = [
      for (final id in keywords)
        if (films.where((f) => _hasKeyword(f, id)).length > 1) id,
    ];
    if (keywords.isNotEmpty) {
      final main = any((shared.isEmpty ? keywords : shared).take(8));
      for (final page in ['1', '2']) {
        await add(
          1,
          _discover(kind, {
            'with_keywords': main,
            if (genres.isNotEmpty) 'with_genres': any(genres),
            'page': page,
          }, cancel),
        );
      }
      await add(
        1,
        _discover(kind, {
          'with_keywords': any(keywords.take(12)),
          // Через кому — усі жанри разом. Один жанр серіалу відповідає
          // кільком жанрам фільму, і тоді досить будь-якого.
          if (genres.isNotEmpty)
            'with_genres': genres.take(2).join(picked.isEmpty ? '|' : ','),
          'sort_by': 'vote_average.desc',
        }, cancel),
      );
    }
    for (final language in {for (final film in films) film.language}) {
      if (language == 'en') continue;
      final own = {
        for (final film in films)
          if (film.language == language) ...genresOf(film),
      };
      await add(
        1.5,
        _discover(kind, {
          'with_original_language': language,
          if (own.isNotEmpty) 'with_genres': any(own),
          'vote_count.gte': '${_minVotes(kind, language)}',
        }, cancel),
      );
    }
    // За людьми TMDB відбирає лише фільми.
    final directors = {for (final film in films) ...film.directors.keys};
    if (directors.isNotEmpty && kind == TitleKind.film) {
      await add(
        1,
        _discover(kind, {'with_crew': any(directors.take(6))}, cancel),
      );
    }
    if (found.isEmpty && failure != null) throw failure!;

    double closeness(FilmCandidate film) {
      final similar = [
        for (final pick in films)
          genreOverlap(
            film.title.genres,
            pick.genres.keys.toSet(),
            kindOfA: kind,
            kindOfB: pick.title.kind,
          ),
      ];
      return hits[film.title.id]! +
          3 * similar.reduce((a, b) => a + b) / similar.length;
    }

    final order = {for (final film in found.values) film: closeness(film)};
    return (order.keys.toList()..sort((a, b) => order[b]!.compareTo(order[a]!)))
        .take(_candidates)
        .toList();
  }

  Future<List<FilmCandidate>> _discover(
    TitleKind kind,
    Map<String, String> parameters,
    CancelSignal cancel,
  ) => _tmdb.discoverFilms(kind, {
    'sort_by': 'vote_count.desc',
    if (kind == TitleKind.film) ...{
      'vote_count.gte': '150',
      'with_runtime.gte': '$_minRuntime',
    } else
      'vote_count.gte': '80',
    ...parameters,
  }, cancel: cancel);

  /// Для інших мов і для серіалів голосів на TMDB значно менше.
  static int _minVotes(TitleKind kind, String language) =>
      language == 'en' && kind == TitleKind.film ? 50 : 20;

  static Iterable<List<FilmCandidate>> _slices(List<FilmCandidate> all) sync* {
    for (var i = 0; i < all.length; i += _atOnce) {
      yield all.sublist(i, min(i + _atOnce, all.length));
    }
  }

  static bool _hasKeyword(FilmTraits film, int id) =>
      film.keywords.containsKey(id) || film.moods.containsKey(id);
}
