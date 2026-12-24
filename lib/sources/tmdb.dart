import 'dart:convert';

import 'package:dio/dio.dart';

import '../search/matching.dart';
import '../search/models.dart';
import '../search/title_group.dart';
import 'release_source.dart';
import 'request_queue.dart';
import 'source_http.dart';

final _api = Uri.https('api.themoviedb.org', '/3/');

/// Постери й широкі зображення з каталогу TMDB.
class Tmdb {
  Tmdb(Dio dio, String key, {Duration gap = const Duration(milliseconds: 150)})
    : _queue = RequestQueue(
        (name, cancel) => _search(dio, key, name, cancel),
        gap: gap,
      );

  /// TMDB просить не перевищувати приблизно 40 запитів за секунду,
  /// черга з паузою робить не більше семи.
  final RequestQueue<List<TmdbTitle>> _queue;

  /// Порожній результат — фільму немає або збіг непевний.
  /// Збій передає [SourceException].
  Future<Artwork> findArtwork(
    TitleGroup group, {
    required CancelSignal cancel,
  }) async {
    // Оригінальна назва однозначніша за переклад.
    for (final name in {?group.originalName, group.name}) {
      final found = pickTmdbTitle(
        await _queue.get(name, cancel),
        names: group.names,
        year: group.year,
        kind: group.kind,
      );
      if (found != null) return found.artwork;
    }
    return noArtwork;
  }

  static Future<List<TmdbTitle>> _search(
    Dio dio,
    String key,
    String name,
    CancelSignal cancel,
  ) async {
    // Довгий ключ (v4) передається заголовком, короткий (v3) — параметром.
    final token = key.length > 40;
    final response = await sourceRequest(
      dio,
      _api
          .resolve('search/multi')
          .replace(
            queryParameters: {
              'query': name,
              'language': 'uk-UA',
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
    return parseTmdbSearch(responseText(response));
  }
}

typedef TmdbTitle = ({
  TitleKind kind,
  Set<String> names,
  int? year,
  Artwork artwork,
});

List<TmdbTitle> parseTmdbSearch(String body) {
  try {
    final {'results': List<Object?> results} = jsonDecode(body) as Map;
    return [
      for (final item in results)
        if (item
            case {'media_type': 'movie' || 'tv'} &&
                final Map<String, Object?> m)
          (
            kind: m['media_type'] == 'tv' ? TitleKind.series : TitleKind.film,
            names: {
              for (final field in const [
                'title',
                'original_title',
                'name',
                'original_name',
              ])
                if (m[field] case final String name) _normal(name),
            },
            year: _year(m['release_date'] ?? m['first_air_date']),
            artwork: (
              poster: _image('w500', m['poster_path']),
              wide: _image('w1280', m['backdrop_path']),
            ),
          ),
    ];
  } on FormatException {
    throw const SourceException(SourceStatus.parseError);
  } on StateError {
    throw const SourceException(SourceStatus.parseError);
  } on TypeError {
    throw const SourceException(SourceStatus.parseError);
  }
}

/// Краще лишити плитку без зображення, ніж показати чужий постер.
TmdbTitle? pickTmdbTitle(
  List<TmdbTitle> found, {
  required List<String> names,
  required int? year,
  required TitleKind kind,
}) {
  final wanted = {for (final name in names) _normal(name)};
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

String _normal(String name) => tokenize(name).join(' ');

int? _year(Object? date) => date is String && date.length >= 4
    ? int.tryParse(date.substring(0, 4))
    : null;

Uri? _image(String size, Object? path) => path is String && path.startsWith('/')
    ? Uri.https('image.tmdb.org', '/t/p/$size$path')
    : null;
