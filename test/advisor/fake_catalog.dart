import 'dart:convert';

import 'package:toloka_client/sources/tmdb.dart';

import '../sources/fake_http.dart';

/// Каталог для радника. «Соляріс» і «Космос» вибирають, решта — кандидати.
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
};

const _genres = {878: 'Фантастика', 18: 'Драма', 12: 'Пригоди', 35: 'Комедія'};
const _keywords = {
  9882: 'space',
  9001: 'ocean planet',
  9002: 'moon base',
  9003: 'family dinner',
  4565: 'dystopia',
};

Map<String, Object?> _summary(int id) {
  final film = _films[id]!;
  return {
    'id': id,
    'title': film['title'],
    'original_title': 'Film $id',
    'release_date': '${film['year']}-01-01',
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
  return {
    ..._summary(id),
    'runtime': film['runtime'] ?? 120,
    'genres': [
      for (final genre in film['genres']! as List<int>)
        {'id': genre, 'name': _genres[genre]},
    ],
    'keywords': {
      'keywords': [
        for (final keyword in film['keywords']! as List<int>)
          {'id': keyword, 'name': _keywords[keyword]},
      ],
    },
    'credits': {
      'crew': [
        {'id': director.hashCode, 'name': director, 'job': 'Director'},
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
      ['movie', final id] when broken.contains(int.parse(id)) => reply(
        '{}',
        status: 500,
      ),
      ['movie', final id] => reply(jsonEncode(filmBody(int.parse(id)))),
      ['discover', 'movie'] => reply(jsonEncode(list(_films.keys))),
      ['search', _] => reply(jsonEncode(list([1]))),
      _ => throw StateError(request.uri.path),
    };
  });
  return (Tmdb(dio, 'key'), seen);
}
