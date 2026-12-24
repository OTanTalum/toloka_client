import 'dart:convert';

import 'package:dio/dio.dart';

import '../search/matching.dart';
import '../search/models.dart';
import '../search/title_group.dart';
import 'release_source.dart';
import 'request_queue.dart';
import 'source_http.dart';

final _api = Uri.https('api.themoviedb.org', '/3/');

/// Каталог TMDB: зображення, актори та їхні фільми.
class Tmdb {
  Tmdb(Dio dio, String key, {Duration gap = const Duration(milliseconds: 150)})
    : _queue = RequestQueue(
        (path, cancel) => _load(dio, key, Uri.parse(path), cancel),
        gap: gap,
      );

  /// Відповіді за адресою без ключа. TMDB просить не перевищувати
  /// приблизно 40 запитів за секунду, черга з паузою робить не більше семи.
  final RequestQueue<String> _queue;

  /// Порожній результат — фільму немає або збіг непевний.
  /// Збій передає [SourceException].
  Future<Artwork> findArtwork(
    TitleGroup group, {
    required CancelSignal cancel,
  }) async => (await _find(group, cancel))?.artwork ?? noArtwork;

  /// Головні актори, для серіалу — за всі сезони.
  Future<List<TmdbActor>> findCast(
    TitleGroup group, {
    required CancelSignal cancel,
  }) async {
    final title = await _find(group, cancel, urgent: true);
    if (title == null) return const [];
    return parseTmdbCast(
      await _get(
        title.kind == TitleKind.series
            ? 'tv/${title.id}/aggregate_credits'
            : 'movie/${title.id}/credits',
        const {},
        cancel,
        urgent: true,
      ),
    );
  }

  Future<List<TmdbRole>> filmography(
    int person, {
    required CancelSignal cancel,
  }) async => parseTmdbFilmography(
    await _get(
      'person/$person/combined_credits',
      const {},
      cancel,
      urgent: true,
    ),
  );

  Future<TmdbTitle?> _find(
    TitleGroup group,
    CancelSignal cancel, {
    bool urgent = false,
  }) async {
    // Оригінальна назва однозначніша за переклад.
    for (final name in {?group.originalName, group.name}) {
      final found = pickTmdbTitle(
        parseTmdbSearch(
          await _get('search/multi', {'query': name}, cancel, urgent: urgent),
        ),
        names: group.names,
        year: group.year,
        kind: group.kind,
      );
      if (found != null) return found;
    }
    return null;
  }

  Future<String> _get(
    String path,
    Map<String, String> parameters,
    CancelSignal cancel, {
    bool urgent = false,
  }) => _queue.get(
    '${Uri(path: path, queryParameters: {...parameters, 'language': 'uk-UA'})}',
    cancel,
    urgent: urgent,
  );

  static Future<String> _load(
    Dio dio,
    String key,
    Uri path,
    CancelSignal cancel,
  ) async {
    // Довгий ключ (v4) передається заголовком, короткий (v3) — параметром.
    final token = key.length > 40;
    final response = await sourceRequest(
      dio,
      _api
          .resolveUri(path)
          .replace(
            queryParameters: {
              ...path.queryParameters,
              if (!token) 'api_key': key,
            },
          ),
      headers: {
        'Accept': 'application/json',
        if (token) 'Authorization': 'Bearer $key',
      },
      cancel: cancel,
    );
    // З недійсним ключем повторювати запити немає сенсу, черга зупиниться.
    if (response.statusCode == 401) {
      throw const SourceException(SourceStatus.blocked);
    }
    ensureSuccess(response);
    return responseText(response);
  }
}

/// Фільм або серіал із каталогу. [names] — нормалізовані, для порівняння.
typedef TmdbTitle = ({
  int id,
  TitleKind kind,
  String title,
  String original,
  Set<String> names,
  int? year,
  Artwork artwork,
});

typedef TmdbActor = ({int id, String name, String? character, Uri? photo});

typedef TmdbRole = ({TmdbTitle title, String? character});

List<TmdbTitle> parseTmdbSearch(String body) => _parse(body, 'results', _title);

List<TmdbActor> parseTmdbCast(String body) {
  const limit = 20;
  return _parse(body, 'cast', (m) {
    if (m case {'id': final int id, 'name': final String name}) {
      final character = switch (m) {
        {'character': final String value} => value,
        // Серіал перелічує ролі за всі сезони.
        {'roles': [{'character': final String value}, ...]} => value,
        _ => '',
      };
      return (
        id: id,
        name: name,
        character: character.isEmpty ? null : character,
        photo: _image('h632', m['profile_path']),
      );
    }
    return null;
  }).take(limit).toList();
}

/// Спершу найвідоміше. Без ток-шоу, новин і появ у ролі самого себе.
List<TmdbRole> parseTmdbFilmography(String body) {
  const talkAndNews = {10763, 10767};
  final self = RegExp(r'^(?:self|himself|herself)\b', caseSensitive: false);
  final seen = <(TitleKind, int)>{};
  final roles = _parse(body, 'cast', (m) {
    final title = _title(m);
    final character = m['character'] is String ? m['character']! as String : '';
    final genres = m['genre_ids'];
    if (title == null ||
        self.hasMatch(character) ||
        (genres is List && genres.any(talkAndNews.contains)) ||
        !seen.add((title.kind, title.id))) {
      return null;
    }
    final votes = m['vote_count'];
    return (
      role: (title: title, character: character.isEmpty ? null : character),
      votes: votes is num ? votes : 0,
    );
  })..sort((a, b) => b.votes.compareTo(a.votes));
  return [for (final r in roles) r.role];
}

/// Елементи списку [field]; ті, з яких [read] нічого не взяв, пропускаються.
List<T> _parse<T extends Object>(
  String body,
  String field,
  T? Function(Map<String, Object?> item) read,
) {
  try {
    final items = (jsonDecode(body) as Map)[field] as List;
    return [
      for (final item in items)
        if (item is Map<String, Object?>) ?read(item),
    ];
  } on FormatException {
    throw const SourceException(SourceStatus.parseError);
  } on TypeError {
    throw const SourceException(SourceStatus.parseError);
  }
}

TmdbTitle? _title(Map<String, Object?> m) {
  final kind = switch (m['media_type']) {
    'movie' => TitleKind.film,
    'tv' => TitleKind.series,
    _ => null,
  };
  final id = m['id'];
  final title = m['title'] ?? m['name'];
  final original = m['original_title'] ?? m['original_name'] ?? title;
  if (kind == null || id is! int || title is! String || original is! String) {
    return null;
  }
  return (
    id: id,
    kind: kind,
    title: title,
    original: original,
    names: {normalName(title), normalName(original)},
    year: _year(m['release_date'] ?? m['first_air_date']),
    artwork: (
      poster: _image('w500', m['poster_path']),
      wide: _image('w1280', m['backdrop_path']),
    ),
  );
}

/// Краще лишити плитку без зображення, ніж показати чужий постер.
TmdbTitle? pickTmdbTitle(
  List<TmdbTitle> found, {
  required List<String> names,
  required int? year,
  required TitleKind kind,
}) {
  final wanted = {for (final name in names) normalName(name)};
  bool yearFits(TmdbTitle t) {
    final actual = t.year;
    if (year == null || actual == null) return true;
    // У роздачі серіалу буває рік сезону, а не першого показу.
    return t.kind == TitleKind.series
        ? actual <= year + 1
        : (actual - year).abs() <= 1;
  }

  int distance(TmdbTitle t) =>
      year == null || t.year == null ? 0 : (t.year! - year).abs();

  final exact = [
    for (final t in found)
      if (t.kind == kind && t.names.any(wanted.contains) && yearFits(t)) t,
  ];
  if (exact.isNotEmpty) {
    return exact.reduce((a, b) => distance(b) < distance(a) ? b : a);
  }
  // Назва могла бути записана інакше. Довіряємо лише єдиному збігу за роком.
  final sameYear = [
    for (final t in found)
      if (year != null && t.kind == kind && t.year == year) t,
  ];
  return sameYear.length == 1 ? sameYear.single : null;
}

int? _year(Object? date) => date is String && date.length >= 4
    ? int.tryParse(date.substring(0, 4))
    : null;

Uri? _image(String size, Object? path) => path is String && path.startsWith('/')
    ? Uri.https('image.tmdb.org', '/t/p/$size$path')
    : null;
