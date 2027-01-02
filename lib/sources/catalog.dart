import '../search/models.dart';
import 'tmdb.dart';

/// Умови добірки з каталогу TMDB.
class CatalogQuery {
  const CatalogQuery({
    required this.kind,
    this.genres = const {},
    this.anyGenre = false,
    this.keywords = const {},
    this.years = anyYears,
    this.recent = false,
    this.sort = SortOrder.newest,
    this.trending = false,
  });

  /// Без цього порога перші місця займають аматорські стрічки без оцінок.
  static const _minVotes = 20;

  /// Кілька захоплених голосів ще не роблять фільм найкращим.
  static const _minRatingVotes = 200;

  /// За рік фільм встигає з'явитися на трекерах, а показ у кіно — минути.
  static const _recentDays = 365;

  final TitleKind kind;
  final Set<int> genres;

  /// Досить одного з [genres], інакше потрібні всі.
  final bool anyGenre;

  /// Досить одного з них: разом слова майже ніколи не трапляються.
  final Set<int> keywords;
  final Years years;

  /// Лише те, що вийшло за останній рік. Тоді [years] не діє.
  final bool recent;

  /// Лише з [SortOrder.inCatalog].
  final SortOrder sort;

  /// Найпопулярніше за тиждень. Порядок задає TMDB, інших умов немає.
  final bool trending;

  CatalogQuery sortedBy(SortOrder sort) => trending
      ? this
      : CatalogQuery(
          kind: kind,
          genres: genres,
          anyGenre: anyGenre,
          keywords: keywords,
          years: years,
          recent: recent,
          sort: sort,
        );

  /// Параметри запиту discover. Майбутні прем'єри не потрапляють.
  Map<String, String> parameters(DateTime now) {
    final date = kind == TitleKind.series
        ? 'first_air_date'
        : 'primary_release_date';
    final today = _day(now);
    final last = '${years.to}-12-31';
    // Порядку за IMDb TMDB не має, його уточнює CatalogNotifier.
    final rated = sort == SortOrder.rating || sort == SortOrder.imdb;
    return {
      'sort_by': switch (sort) {
        SortOrder.popular => 'popularity.desc',
        SortOrder.rating || SortOrder.imdb => 'vote_average.desc',
        _ => '$date.desc',
      },
      if (recent)
        '$date.gte': _day(DateTime(now.year, now.month, now.day - _recentDays))
      else if (years.from case final from?)
        '$date.gte': '$from-01-01',
      '$date.lte': !recent && years.to != null && last.compareTo(today) < 0
          ? last
          : today,
      'vote_count.gte': '${rated ? _minRatingVotes : _minVotes}',
      if (genres.isNotEmpty) 'with_genres': _join(genres, any: anyGenre),
      if (keywords.isNotEmpty) 'with_keywords': _join(keywords, any: true),
    };
  }

  static String _day(DateTime date) => date.toIso8601String().substring(0, 10);

  /// Порядок сталий, щоб той самий запит не надсилався двічі.
  static String _join(Set<int> ids, {required bool any}) =>
      (ids.toList()..sort()).join(any ? '|' : ',');

  (TitleKind, String, bool, String, Years, bool, SortOrder, bool) get _key => (
    kind,
    _join(genres, any: false),
    anyGenre,
    _join(keywords, any: true),
    years,
    recent,
    sort,
    trending,
  );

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

/// Частка спільних жанрів від 0 до 1. Жанри фільму й серіалу зіставляються
/// за переліком серіалів.
double genreOverlap(
  Set<int> a,
  Set<int> b, {
  required TitleKind kindOfA,
  required TitleKind kindOfB,
}) {
  Set<int> common(Set<int> ids, TitleKind from) => kindOfA == kindOfB
      ? ids
      : {
          for (final id in ids)
            ...matchingGenres(id, from: from, to: TitleKind.series),
        };
  final first = common(a, kindOfA);
  final second = common(b, kindOfB);
  if (first.isEmpty || second.isEmpty) return 0;
  return first.intersection(second).length / first.union(second).length;
}

/// Чи має знайдене на трекерах усі [genres] (з переліку фільмів) і хоча б
/// одне з [keywords].
bool matchesFacts(
  CatalogFacts facts, {
  required TitleKind kind,
  required Set<int> genres,
  required Set<int> keywords,
}) =>
    genres.every(
      (id) => matchingGenres(
        id,
        from: TitleKind.film,
        to: kind,
      ).any(facts.genres.contains),
    ) &&
    (keywords.isEmpty || keywords.any(facts.keywords.contains));

/// Жанри для фільтра: перелік фільмів, як його називає TMDB. Для серіалів
/// їх перекладає [matchingGenres].
const filmGenres = <int, String>{
  28: 'Бойовик',
  12: 'Пригоди',
  16: 'Мультфільм',
  35: 'Комедія',
  80: 'Кримінал',
  99: 'Документальний',
  18: 'Драма',
  10751: 'Сімейний',
  14: 'Фентезі',
  36: 'Історичний',
  27: 'Жахи',
  10402: 'Музика',
  9648: 'Детектив',
  10749: 'Мелодрама',
  878: 'Фантастика',
  53: 'Трилер',
  10752: 'Військовий',
  37: 'Вестерн',
};
