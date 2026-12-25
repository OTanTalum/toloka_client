import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/catalog.dart';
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
}
