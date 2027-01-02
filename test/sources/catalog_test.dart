import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/catalog.dart';
import 'package:toloka_client/sources/keywords.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/tmdb.dart';

import 'fake_http.dart';

void main() {
  test('добірка: лише те, що вже вийшло й має оцінки', () {
    final now = DateTime(2026, 12, 25, 23);
    expect(
      const CatalogQuery(
        kind: TitleKind.film,
        genres: {878, 27},
      ).parameters(now),
      {
        'sort_by': 'primary_release_date.desc',
        'primary_release_date.lte': '2026-12-25',
        'vote_count.gte': '20',
        'with_genres': '27,878',
      },
    );
    final series = const CatalogQuery(
      kind: TitleKind.series,
      genres: {10765, 18},
      anyGenre: true,
    ).parameters(now);
    expect(series['first_air_date.lte'], '2026-12-25');
    expect(series['with_genres'], '18|10765');
  });

  test('однакові умови — той самий запит', () {
    CatalogQuery query(Set<int> genres) =>
        CatalogQuery(kind: TitleKind.film, genres: genres);
    expect(query({1, 2}), query({2, 1}));
    expect(query({1, 2}).hashCode, query({2, 1}).hashCode);
    expect(query({1}), isNot(query({2})));
  });

  test('сортування й роки добірки', () {
    Map<String, String> parameters(SortOrder sort, Years years) => CatalogQuery(
      kind: TitleKind.film,
      sort: sort,
      years: years,
    ).parameters(DateTime(2026, 12, 25));
    final popular = parameters(SortOrder.popular, (from: 2010, to: 2015));
    expect(popular['sort_by'], 'popularity.desc');
    expect(popular['primary_release_date.gte'], '2010-01-01');
    expect(popular['primary_release_date.lte'], '2015-12-31');
    final rating = parameters(SortOrder.rating, (from: null, to: 2026));
    expect(rating['sort_by'], 'vote_average.desc');
    expect(rating['vote_count.gte'], '200');
    // Цей рік ще триває, майбутніх прем'єр не показуємо.
    expect(rating['primary_release_date.lte'], '2026-12-25');
    expect(rating, isNot(contains('primary_release_date.gte')));
  });

  test('лише за останній рік', () {
    const query = CatalogQuery(
      kind: TitleKind.film,
      recent: true,
      sort: SortOrder.popular,
    );
    final parameters = query.parameters(DateTime(2026, 12, 25));
    expect(parameters['sort_by'], 'popularity.desc');
    expect(parameters['primary_release_date.gte'], '2025-12-25');
    expect(parameters['primary_release_date.lte'], '2026-12-25');
    expect(
      query,
      isNot(const CatalogQuery(kind: TitleKind.film, sort: SortOrder.popular)),
    );
    // Інший порядок не повертає старих фільмів.
    expect(query.sortedBy(SortOrder.rating).recent, isTrue);
  });

  test('ключові слова: досить одного, запити з різними словами різні', () {
    const query = CatalogQuery(kind: TitleKind.film, keywords: {4238, 818});
    expect(query.parameters(DateTime(2026))['with_keywords'], '818|4238');
    expect(query, isNot(const CatalogQuery(kind: TitleKind.film)));
  });

  test('слова: перекладені спершу, без службових, вражень і повторів', () {
    expect(
      readableKeywords(const [
        (id: 1, name: 'giant worm'),
        (id: 163074, name: 'super villain'),
        (id: 194404, name: 'supervillain'),
        (id: 179430, name: 'aftercreditsstinger'),
        (id: 325765, name: 'amused'),
        (id: 9882, name: 'space'),
      ]),
      [
        (id: 163074, name: 'суперлиходій'),
        (id: 9882, name: 'космос'),
        (id: 1, name: 'giant worm'),
      ],
    );
  });

  test('ключові слова серіалу лежать в іншому полі', () {
    for (final field in ['keywords', 'results']) {
      final details = parseTmdbDetails(
        jsonEncode({
          'genres': <Object>[],
          'keywords': {
            field: [
              {'id': 9882, 'name': 'space'},
            ],
          },
        }),
      );
      expect(details.keywords.single.name, 'космос');
    }
  });

  test('жанри потрібні всі, слово — будь-яке', () {
    bool matches(
      TitleKind kind,
      Set<int> has, {
      Set<int> genres = const {},
      Set<int> words = const {},
    }) => matchesFacts(
      (genres: has, rating: null, keywords: {9882}),
      kind: kind,
      genres: genres,
      keywords: words,
    );
    expect(matches(TitleKind.film, {878, 27}, genres: {878, 27}), isTrue);
    expect(matches(TitleKind.film, {878}, genres: {878, 27}), isFalse);
    // Серіал має свій номер фантастики, а жахів там немає.
    expect(matches(TitleKind.series, {10765}, genres: {878}), isTrue);
    expect(matches(TitleKind.series, {10765}, genres: {27}), isFalse);
    expect(matches(TitleKind.film, {}, words: {9882, 1}), isTrue);
    expect(matches(TitleKind.film, {}, words: {1}), isFalse);
  });

  test('кілька голосів — ще не оцінка', () {
    double? rating(int votes) => parseTmdbSearch(
      jsonEncode({
        'results': [
          {
            'id': 1,
            'media_type': 'movie',
            'title': 'A',
            'vote_average': 9,
            'vote_count': votes,
          },
        ],
      }),
    ).single.rating;
    expect(rating(19), isNull);
    expect(rating(20), 9);
  });

  test('жанри фільмів і серіалів зіставляються', () {
    Set<int> toSeries(int id) =>
        matchingGenres(id, from: TitleKind.film, to: TitleKind.series);
    Set<int> toFilm(int id) =>
        matchingGenres(id, from: TitleKind.series, to: TitleKind.film);
    expect(toSeries(878), {10765});
    expect(toSeries(27), isEmpty);
    expect(toFilm(10765), {14, 878});
    expect(toFilm(35), {35});
    expect(matchingGenres(27, from: TitleKind.film, to: TitleKind.film), {27});
  });

  test('сторінка добірки знає тип і чи є ще', () async {
    final (dio, seen) = fakeDio(
      (request) => reply(
        jsonEncode({
          'page': 2,
          'total_pages': 3,
          'results': [
            {'id': 5, 'name': 'Shadows', 'first_air_date': '2019-01-01'},
            {'id': 6},
          ],
        }),
      ),
    );
    final page = await Tmdb(dio, 'k', gap: Duration.zero).discover(
      const CatalogQuery(kind: TitleKind.series),
      page: 2,
      cancel: CancelSignal(),
    );
    expect(seen.single.uri.path, '/3/discover/tv');
    expect(seen.single.uri.queryParameters['page'], '2');
    expect(page.titles.single.kind, TitleKind.series);
    expect(page.titles.single.year, 2019);
    expect(page.hasMore, isTrue);

    CatalogResults parse(int page, int total) => parseCatalogPage(
      jsonEncode({'page': page, 'total_pages': total, 'results': []}),
      TitleKind.film,
    );
    expect(parse(3, 3).hasMore, isFalse);
    // Далі TMDB відповідає помилкою.
    expect(parse(500, 1000).hasMore, isFalse);
  });

  test('пошук назви бере кілька сторінок, а рік перевіряє сам', () async {
    final seen = <Map<String, String>>[];
    final (dio, _) = fakeDio((request) {
      final query = request.uri.queryParameters;
      seen.add(query);
      final page = int.parse(query['page'] ?? '1');
      return reply(
        jsonEncode({
          'page': page,
          'total_pages': query['query'] == 'дюна 2021' ? 1 : 9,
          'results': [
            if (query['query'] != 'дюна 2021')
              for (final year in [2021, 1984])
                {
                  'id': page * 10000 + year,
                  'media_type': 'movie',
                  'title': 'Дюна',
                  'release_date': '$year-01-01',
                },
          ],
        }),
      );
    });
    final tmdb = Tmdb(dio, 'key', gap: Duration.zero);
    Future<List<int>> sizes(String query) => tmdb
        .searchTitles(query, cancel: CancelSignal())
        .map((titles) => titles.length)
        .toList();
    expect(await sizes('дюна'), [2, 4, 6]);
    expect(seen, hasLength(3));
    expect(await sizes('дюна 2021'), [1, 2, 3]);
  });
}
