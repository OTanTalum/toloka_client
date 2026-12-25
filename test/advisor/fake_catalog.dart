import 'dart:convert';

import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/tmdb.dart';

import '../sources/fake_http.dart';

/// Каталог для радника. «Соляріс» і «Космос» вибирають, решта — кандидати.
/// Номери від 20 — серіали.
const _films = <int, Map<String, Object?>>{
  1: {
    'title': 'Соляріс',
    'year': 2002,
    'genres': [878, 18],
    'keywords': [9882, 9001, 4565],
    'director': 'Режисер А',
  },
  2: {
    'title': 'Космос',
    'year': 2004,
    'genres': [878, 12],
    'keywords': [9882, 9002],
    'director': 'Режисер Б',
  },
  10: {
    'title': 'Близький',
    'year': 2003,
    'genres': [878, 18],
    'keywords': [9882, 9001],
    'director': 'Режисер А',
  },
  11: {
    'title': 'Далекий',
    'year': 1960,
    'genres': [35],
    'keywords': [9003],
    'director': 'Режисер В',
  },
  12: {
    'title': 'Середній',
    'year': 2010,
    'genres': [878],
    'keywords': [9882],
    'director': 'Режисер В',
  },
  13: {
    'title': 'Короткий',
    'year': 2003,
    'genres': [878, 18],
    'keywords': [9882, 9001],
    'director': 'Режисер А',
    'runtime': 12,
  },
  20: {
    'title': 'Станція',
    'year': 2005,
    'genres': [10765, 18],
    'keywords': [9882, 9001],
    'director': 'Режисер А',
  },
  21: {
    'title': 'Кухня',
    'year': 1990,
    'genres': [35],
    'keywords': [9003],
    'director': 'Режисер Г',
  },
  22: {
    'title': 'Вечірнє шоу',
    'year': 2005,
    'genres': [10767, 18],
    'keywords': [9882],
    'director': 'Режисер Г',
  },
};

TitleKind _kind(int id) => id < 20 ? TitleKind.film : TitleKind.series;

TmdbTitle catalogTitle(int id) => parseTmdbTitle(_summary(id), _kind(id))!;

const _genres = {
  878: 'Фантастика',
  18: 'Драма',
  12: 'Пригоди',
  35: 'Комедія',
  10765: 'Науково фантастичний',
  10767: 'Ток-шоу',
};
const _keywords = {
  9882: 'space',
  9001: 'ocean planet',
  9002: 'moon base',
  9003: 'family dinner',
  4565: 'dystopia',
};

Map<String, Object?> _summary(int id) {
  final film = _films[id]!;
  final series = _kind(id) == TitleKind.series;
  return {
    'id': id,
    'media_type': series ? 'tv' : 'movie',
    series ? 'name' : 'title': film['title'],
    series ? 'original_name' : 'original_title': 'Film $id',
    series ? 'first_air_date' : 'release_date': '${film['year']}-01-01',
    'poster_path': '/$id.jpg',
    'genre_ids': film['genres'],
    'original_language': 'en',
    'vote_count': 1000,
    'vote_average': 7.5,
  };
}

Map<String, Object?> filmBody(int id) {
  final film = _films[id]!;
  final director = film['director']! as String;
  final series = _kind(id) == TitleKind.series;
  return {
    ..._summary(id),
    if (!series) 'runtime': film['runtime'] ?? 120,
    if (series)
      'created_by': [
        {'id': director.hashCode, 'name': director},
      ],
    'genres': [
      for (final genre in film['genres']! as List<int>)
        {'id': genre, 'name': _genres[genre]},
    ],
    'keywords': {
      series ? 'results' : 'keywords': [
        for (final keyword in film['keywords']! as List<int>)
          {'id': keyword, 'name': _keywords[keyword]},
      ],
    },
    'credits': {
      'crew': [
        if (!series)
          {'id': director.hashCode, 'name': director, 'job': 'Director'}
        else
          {'id': 999, 'name': 'Режисер серії', 'job': 'Director'},
      ],
    },
  };
}

/// [broken] — фільми, дані яких не завантажуються; [offline] — не працює
/// весь каталог.
(Tmdb, List<Seen>) fakeCatalog({
  Set<int> broken = const {},
  bool Function()? offline,
}) {
  final (dio, seen) = fakeDio((request) {
    if (offline?.call() ?? false) return reply('{}', status: 500);
    Map<String, Object?> list(Iterable<int> ids) => {
      'page': 1,
      'total_pages': 1,
      'results': [for (final id in ids) _summary(id)],
    };
    final path = request.uri.pathSegments.skip(1).toList();
    return switch (path) {
      ['movie', final id, 'recommendations'] => reply(
        jsonEncode(list(id == '1' ? [2, 10, 11, 13] : [12])),
      ),
      ['tv', _, 'recommendations'] => reply(jsonEncode(list([20, 21, 22]))),
      ['movie' || 'tv', final id] when broken.contains(int.parse(id)) => reply(
        '{}',
        status: 500,
      ),
      ['movie' || 'tv', final id] => reply(jsonEncode(filmBody(int.parse(id)))),
      ['discover', final type] => reply(
        jsonEncode(
          list(
            _films.keys.where(
              (id) => (_kind(id) == TitleKind.series) == (type == 'tv'),
            ),
          ),
        ),
      ),
      ['search', _] => reply(jsonEncode(list([1, 20]))),
      _ => throw StateError(request.uri.path),
    };
  });
  return (Tmdb(dio, 'key'), seen);
}
