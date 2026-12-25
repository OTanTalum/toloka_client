import '../search/models.dart';
import 'tmdb.dart';

/// Умови добірки з каталогу TMDB.
class CatalogQuery {
  const CatalogQuery({
    required this.kind,
    this.genres = const {},
    this.anyGenre = false,
    this.keywords = const {},
  });

  /// Без цього порога перші місця займають аматорські стрічки без оцінок.
  static const _minVotes = 20;

  final TitleKind kind;
  final Set<int> genres;

  /// Досить одного з [genres], інакше потрібні всі.
  final bool anyGenre;

  /// Досить одного з них: разом слова майже ніколи не трапляються.
  final Set<int> keywords;

  /// Параметри запиту discover. Майбутні прем'єри не потрапляють.
  Map<String, String> parameters(DateTime now) {
    final date = kind == TitleKind.series
        ? 'first_air_date'
        : 'primary_release_date';
    return {
      'sort_by': '$date.desc',
      '$date.lte': _day(now),
      'vote_count.gte': '$_minVotes',
      if (genres.isNotEmpty) 'with_genres': _join(genres, any: anyGenre),
      if (keywords.isNotEmpty) 'with_keywords': _join(keywords, any: true),
    };
  }

  static String _day(DateTime date) => date.toIso8601String().substring(0, 10);

  /// Порядок сталий, щоб той самий запит не надсилався двічі.
  static String _join(Set<int> ids, {required bool any}) =>
      (ids.toList()..sort()).join(any ? '|' : ',');

  (TitleKind, String, bool, String) get _key =>
      (kind, _join(genres, any: false), anyGenre, _join(keywords, any: true));

  @override
  bool operator ==(Object other) => other is CatalogQuery && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}

typedef CatalogResults = ({List<TmdbTitle> titles, bool hasMore});

/// Жанр фільму → жанр серіалу. TMDB має для них різні переліки.
const _seriesGenres = {
  28: 10759, // бойовик → екшн і пригоди
  12: 10759,
  16: 16,
  35: 35,
  80: 80,
  99: 99,
  18: 18,
  10751: 10751,
  14: 10765, // фентезі → фантастика
  878: 10765,
  9648: 9648,
  10752: 10768, // військовий → політика та війна
  37: 37,
};

/// Жанри [to], що відповідають жанру [id] з переліку [from].
/// Порожньо — відповідника немає, наприклад жахів серед серіалів.
Set<int> matchingGenres(
  int id, {
  required TitleKind from,
  required TitleKind to,
}) {
  if (from == to) return {id};
  if (to == TitleKind.series) return {?_seriesGenres[id]};
  return {
    for (final MapEntry(:key, :value) in _seriesGenres.entries)
      if (value == id) key,
  };
}
