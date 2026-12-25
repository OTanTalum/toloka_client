import 'dart:math';

import '../search/models.dart';
import '../sources/catalog.dart';
import '../sources/keywords.dart';
import 'film_traits.dart';

/// Ознаки, за якими порівнюються фільми. [weight] — частка в підсумку.
enum Trait {
  genres('Жанри', null, 0.25),
  keywords('Ключові слова', 'про що фільм', 0.30),
  director('Режисер', 'для серіалу — автор', 0.15),
  style('Стиль', 'настрій, оператор, музика', 0.20),
  years('Роки', null, 0.10);

  const Trait(this.label, this.hint, this.weight);
  final String label;
  final String? hint;
  final double weight;
}

enum Importance {
  none('Байдуже', 0),
  normal('Звичайно', 1),
  high('Важливо', 3);

  const Importance(this.label, this.factor);
  final String label;
  final double factor;
}

typedef Preferences = Map<Trait, Importance>;

/// Рекомендований фільм чи серіал. [traits] — схожість за кожною ознакою, від 0 до 1.
class FilmMatch {
  const FilmMatch({
    required this.film,
    required this.traits,
    required this.quality,
    required this.genres,
    required this.keywords,
    required this.moods,
    required this.directors,
    required this.crew,
  });

  final FilmTraits film;
  final Map<Trait, double> traits;

  /// Множник за оцінкою TMDB, від 0,85 до 1.
  final double quality;

  /// Що спільного з вибраними фільмами.
  final List<String> genres;
  final List<String> keywords;
  final List<String> moods;

  /// Режисер і назви вибраних фільмів, які він зняв.
  final Map<String, List<String>> directors;
  final List<({String name, CrewRole role})> crew;

  double score(Preferences preferences) {
    double weight(Trait t) =>
        t.weight * (preferences[t] ?? Importance.normal).factor;
    final total = Trait.values.fold(0.0, (sum, t) => sum + weight(t));
    // Коли байдуже все, важить усе порівну зі звичайним.
    if (total == 0) return score(const {});
    final sum = Trait.values.fold(
      0.0,
      (sum, t) => sum + weight(t) * traits[t]!,
    );
    return quality * sum / total;
  }
}

/// Порівнює [candidates] з вибраними фільмами [picks].
///
/// Кожен кандидат порівнюється з кожним вибраним. Підсумок ознаки — на 60%
/// середня схожість і на 40% найкраща: інакше з різножанровим вибором
/// не лишилося б жодного схожого фільму.
List<FilmMatch> compareFilms(
  List<FilmTraits> picks,
  List<FilmTraits> candidates,
) {
  if (picks.isEmpty) return const [];
  // Рідкісне ключове слово каже про схожість більше за поширене.
  final frequency = <int, int>{};
  for (final film in [...picks, ...candidates]) {
    for (final id in film.keywords.keys) {
      frequency[id] = (frequency[id] ?? 0) + 1;
    }
  }
  final count = picks.length + candidates.length;
  double rarity(int id) => pow(log(1 + count / frequency[id]!), 2).toDouble();

  double mix(FilmTraits film, double Function(FilmTraits, FilmTraits) similar) {
    final all = [for (final pick in picks) similar(pick, film)];
    final average = all.reduce((a, b) => a + b) / all.length;
    return 0.6 * average + 0.4 * all.reduce(max);
  }

  final keywords = [
    for (final film in candidates) mix(film, (a, b) => _keywords(a, b, rarity)),
  ];
  final styles = [for (final film in candidates) mix(film, _style)];
  // Навіть дуже схожі фільми мають мало спільних слів, тому найближчий
  // кандидат стає мірилом для решти. Нижня межа не дає випадковому збігу
  // стати повним.
  final keywordScale = keywords.fold(0.08, max);
  final styleScale = styles.fold(0.3, max);

  return [
    for (final (index, film) in candidates.indexed)
      FilmMatch(
        film: film,
        traits: {
          Trait.genres: mix(
            film,
            (a, b) => genreOverlap(
              a.genres.keys.toSet(),
              b.genres.keys.toSet(),
              kindOfA: a.title.kind,
              kindOfB: b.title.kind,
            ),
          ),
          Trait.keywords: sqrt(keywords[index] / keywordScale),
          Trait.director: mix(
            film,
            (a, b) => a.directors.keys.any(b.directors.containsKey) ? 1.0 : 0.0,
          ),
          Trait.style: styles[index] / styleScale,
          Trait.years: mix(film, _years),
        },
        quality: _quality(film),
        genres: [
          for (final MapEntry(key: id, value: name) in film.genres.entries)
            if (picks.any((p) => _hasGenre(p, id, film.title.kind))) name,
        ],
        keywords: _shared(picks, film, (f) => f.keywords, rarity: rarity),
        moods: _shared(picks, film, (f) => f.moods),
        directors: {
          for (final MapEntry(key: id, value: name) in film.directors.entries)
            if (picks.any((p) => p.directors.containsKey(id)))
              name: [
                for (final pick in picks)
                  if (pick.directors.containsKey(id)) pick.title.title,
              ],
        },
        crew: [
          for (final MapEntry(key: id, value: person) in film.crew.entries)
            // Режисера, який сам пише сценарії, уже названо.
            if (!film.directors.containsKey(id) &&
                picks.any((p) => p.crew.containsKey(id)))
              person,
        ],
      ),
  ];
}

/// Від найсхожішого. За рівної схожості першим іде відоміший.
List<FilmMatch> rankFilms(List<FilmMatch> matches, Preferences preferences) {
  final scores = {for (final m in matches) m: m.score(preferences)};
  return [...matches]..sort((a, b) {
    final byScore = scores[b]!.compareTo(scores[a]!);
    return byScore != 0 ? byScore : b.film.votes.compareTo(a.film.votes);
  });
}

bool _hasGenre(FilmTraits film, int id, TitleKind kind) => matchingGenres(
  id,
  from: kind,
  to: film.title.kind,
).any(film.genres.containsKey);

/// Частка спільного серед усього, що є в обох.
double _overlap(Iterable<int> a, Iterable<int> b) {
  final first = a.toSet();
  final second = b.toSet();
  if (first.isEmpty || second.isEmpty) return 0;
  return first.intersection(second).length / first.union(second).length;
}

double _keywords(FilmTraits a, FilmTraits b, double Function(int) rarity) {
  double sum(Iterable<int> ids) => ids.fold(0, (s, id) => s + rarity(id));
  final size = sqrt(sum(a.keywords.keys) * sum(b.keywords.keys));
  if (size == 0) return 0;
  return min(1, 2 * sum(a.keywords.keys.where(b.keywords.containsKey)) / size);
}

double _style(FilmTraits a, FilmTraits b) {
  final mood = min(1.0, 2 * _overlap(a.moods.keys, b.moods.keys));
  final people = a.crew.keys.where(b.crew.containsKey).length;
  // Англійською знято більшість фільмів, тож такий збіг мало що каже.
  final language = a.language != b.language
      ? 0.0
      : a.language == 'en'
      ? 0.4
      : 1.0;
  return 0.45 * mood + 0.35 * min(1, people / 2) + 0.2 * language;
}

/// 12 років різниці зменшують схожість приблизно до третини.
double _years(FilmTraits a, FilmTraits b) {
  final (first, second) = (a.title.year, b.title.year);
  if (first == null || second == null) return 0;
  return exp(-pow((first - second) / 12, 2));
}

/// Оцінка з кількома голосами тяжіє до середньої.
double _quality(FilmTraits film) {
  const averageRating = 6.5;
  const averageVotes = 500;
  final rating =
      (film.rating * film.votes + averageRating * averageVotes) /
      (film.votes + averageVotes);
  return 0.85 + 0.15 * ((rating - 5) / 3).clamp(0, 1);
}

List<String> _shared(
  List<FilmTraits> picks,
  FilmTraits film,
  Map<int, String> Function(FilmTraits) of, {
  double Function(int id)? rarity,
}) {
  final ids = [
    for (final id in of(film).keys)
      if (picks.any((p) => of(p).containsKey(id))) id,
  ];
  if (rarity != null) ids.sort((a, b) => rarity(b).compareTo(rarity(a)));
  final names = {for (final id in ids) id: of(film)[id]!};
  return rarity == null ? names.values.toList() : _keywordNames(names);
}

/// Спершу назви українською. Кілька номерів можуть мати одну назву.
List<String> _keywordNames(Map<int, String> keywords) => {
  for (final MapEntry(key: id, value: name) in keywords.entries)
    if (ukrainianKeywords.containsKey(id)) name,
  ...keywords.values,
}.toList();

/// Що спільного у вибраних фільмах: спершу те, що трапляється частіше.
class TasteProfile {
  TasteProfile(List<FilmTraits> picks)
    : genres = _frequent(picks, (f) => f.genres).values.toList(),
      keywords = _keywordNames(_frequent(picks, (f) => f.keywords)),
      moods = _frequent(picks, (f) => f.moods).values.toList(),
      directors = _frequent(picks, (f) => f.directors).values.toList(),
      years = _range(picks);

  final List<String> genres;
  final List<String> keywords;
  final List<String> moods;
  final List<String> directors;
  final (int, int)? years;

  static Map<int, String> _frequent(
    List<FilmTraits> picks,
    Map<int, String> Function(FilmTraits) of,
  ) => {
    for (final id in frequentIds(picks.map((f) => of(f).keys)))
      id: picks.map((f) => of(f)[id]).nonNulls.first,
  };

  static (int, int)? _range(List<FilmTraits> picks) {
    final years = picks.map((f) => f.title.year).nonNulls;
    return years.isEmpty ? null : (years.reduce(min), years.reduce(max));
  }
}

/// Номери від найчастішого. Однаково часті лишаються в порядку появи.
List<int> frequentIds(Iterable<Iterable<int>> lists) {
  final counts = <int, int>{};
  for (final id in lists.expand((ids) => ids)) {
    counts[id] = (counts[id] ?? 0) + 1;
  }
  final ids = counts.keys.toList();
  final position = {for (final (index, id) in ids.indexed) id: index};
  return ids..sort((a, b) {
    final byCount = counts[b]!.compareTo(counts[a]!);
    return byCount != 0 ? byCount : position[a]!.compareTo(position[b]!);
  });
}
