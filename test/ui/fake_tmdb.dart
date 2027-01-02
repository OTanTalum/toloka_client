import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:toloka_client/sources/imdb_ratings.dart';
import 'package:toloka_client/sources/tmdb.dart';

import '../sources/fake_http.dart';

/// Оцінки IMDb за номером фільму в [fakeTmdb]; [broken] дають збій,
/// а [ready] затримує всі відповіді.
ImdbRatings fakeImdb(
  Map<int, double?> scores, {
  Set<int> broken = const {},
  Future<void>? ready,
}) {
  final (dio, _) = fakeDio((request) {
    final id = RegExp(r'(tt\d+)\.json$').firstMatch(request.uri.path)![1]!;
    final number = int.parse(id.substring(2));
    if (broken.contains(number)) return reply('', status: 500);
    if (!scores.containsKey(number)) return reply('', status: 404);
    return reply(
      jsonEncode({
        'meta': {'imdb_id': id, 'imdbRating': scores[number]?.toString()},
      }),
    );
  });
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        await ready;
        handler.next(options);
      },
    ),
  );
  return ImdbRatings(dio);
}

/// Запит ряду «Популярні …» з головної: популярне за останній рік.
bool isGenreRail(Uri uri) =>
    uri.path.contains('/discover/') &&
    uri.queryParameters['sort_by'] == 'popularity.desc' &&
    uri.queryParameters.keys.any((key) => key.endsWith('date.gte'));

/// Каталог із двох «Дюн» на трекерах і «Вонки», якої там немає.
/// [seen] отримує всі запити, [search] — назви, які знаходить пошук,
/// [trending] — чи є тренди, [genres] — чи є популярне в жанрах на головній,
/// [byId] — чи має відповідь за номером назву «Дюни».
Tmdb fakeTmdb({
  String overview = 'Пол Атрід летить на Арракіс.',
  List<Uri>? seen,
  List<String> search = const ['Дюна', 'Дюна: Частина друга'],
  bool trending = false,
  bool genres = false,
  bool byId = false,
}) {
  Map<String, Object?> film(int id, String title, String original, int year) =>
      {
        'id': id,
        'media_type': 'movie',
        'title': title,
        'original_title': original,
        'release_date': '$year-01-01',
        'poster_path': '/$id.jpg',
        'character': 'X',
        'genre_ids': [878, if (id == 3) 12],
        'vote_average': id == 3 ? 8.2 : 7.8,
        'vote_count': 1000,
      };
  final dune = film(1, 'Дюна', 'Dune', 2021);
  final wonka = film(2, 'Вонка', 'Wonka', 2023);
  final (dio, _) = fakeDio((request) {
    seen?.add(request.uri);
    return reply(
      jsonEncode(switch (request.uri.path) {
        _ when !genres && isGenreRail(request.uri) => {'results': []},
        '/3/search/multi' => {
          'results': [
            for (final item in [
              dune,
              film(3, 'Дюна: Частина друга', 'Dune: Part Two', 2024),
              wonka,
            ])
              if (search.contains(item['title'])) item,
          ],
        },
        final path when path.endsWith('/external_ids') => {
          'imdb_id': 'tt000000${path.split('/')[3]}',
        },
        '/3/movie/2' => {...wonka, 'overview': 'Шоколад.', 'genres': []},
        '/3/movie/1' || '/3/movie/3' => {
          if (byId) ...dune,
          'overview': overview,
          'genres': [
            {'id': 878, 'name': 'Фантастика'},
            {'id': 12, 'name': 'Пригоди'},
          ],
          'keywords': {
            'keywords': [
              {'id': 1, 'name': 'giant worm'},
              {'id': 818, 'name': 'based on novel or book'},
              {'id': 179430, 'name': 'aftercreditsstinger'},
              for (var i = 2; i < 14; i++) {'id': i, 'name': 'word $i'},
            ],
          },
          'recommendations': {
            'results': [
              film(4, 'Прибуття', 'Arrival', 2016),
              film(2, 'Вонка', 'Wonka', 2023),
              if (request.uri.path.endsWith('1'))
                film(3, 'Дюна: Частина друга', 'Dune: Part Two', 2024),
            ],
          },
          'credits': {
            'cast': [
              {'id': 7, 'name': 'Timothée Chalamet', 'character': 'Paul'},
              for (var i = 0; i < 6; i++)
                {'id': 10 + i, 'name': 'Актор $i', 'character': 'Y'},
            ],
            'crew': [
              {
                'id': 21,
                'name': 'Ганс Ціммер',
                'job': 'Original Music Composer',
              },
              {'id': 20, 'name': 'Дені Вільнев', 'job': 'Screenplay'},
              {'id': 20, 'name': 'Дені Вільнев', 'job': 'Director'},
            ],
          },
        },
        '/3/discover/movie' => {
          'page': int.parse(request.uri.queryParameters['page']!),
          'total_pages': 2,
          'results': request.uri.queryParameters['page'] == '1'
              ? [dune, film(2, 'Вонка', 'Wonka', 2023)]
              : [film(3, 'Дюна: Частина друга', 'Dune: Part Two', 2024)],
        },
        '/3/movie/1/recommendations' => {
          'page': int.parse(request.uri.queryParameters['page'] ?? '1'),
          'total_pages': 2,
          'results': request.uri.queryParameters['page'] == '2'
              ? [film(4, 'Прибуття', 'Arrival', 2016)]
              : [film(3, 'Дюна: Частина друга', 'Dune: Part Two', 2024), wonka],
        },
        '/3/search/keyword' => {
          'results': [
            {'id': 9882, 'name': 'space'},
            {'id': 3388, 'name': 'space colony'},
          ],
        },
        '/3/trending/movie/week' => {
          'page': int.parse(request.uri.queryParameters['page'] ?? '1'),
          'total_pages': 2,
          'results': [
            if (trending)
              if (request.uri.queryParameters['page'] == '2')
                film(3, 'Дюна: Частина друга', 'Dune: Part Two', 2024)
              else ...[dune, wonka],
          ],
        },
        '/3/trending/tv/week' => {
          'results': [
            if (trending)
              for (final (i, name) in ['Чорнобиль', 'Тіні', 'Хвиля'].indexed)
                {
                  'id': 50 + i,
                  'media_type': 'tv',
                  'name': name,
                  'original_name': name,
                  'first_air_date': '2019-05-06',
                  'poster_path': '/5$i.jpg',
                },
          ],
        },
        '/3/discover/tv' => {'page': 1, 'total_pages': 1, 'results': []},
        final path when path.startsWith('/3/person/') => {
          'cast': [dune, film(2, 'Вонка', 'Wonka', 2023)],
          'crew': [
            {...film(4, 'Прибуття', 'Arrival', 2016), 'job': 'Director'},
          ],
        },
        final path => throw StateError(path),
      }),
    );
  });
  return Tmdb(dio, 'key');
}
