import 'dart:convert';

import 'package:dio/dio.dart';

import '../search/matching.dart';
import 'release_source.dart';
import 'source_http.dart';
import 'tmdb.dart';

typedef Score = ({double value, int? votes});

Score? _score(Object? value, Object? votes) {
  if (value is! num || !value.isFinite || value <= 0 || value > 10) return null;
  if (votes is num && votes <= 0) return null;
  return (value: value.toDouble(), votes: votes is num ? votes.toInt() : null);
}

/// null — номера немає або він не схожий на справжній.
String? parseImdbId(Object? id) =>
    id is String && RegExp(r'^tt\d{7,10}$').hasMatch(id) ? id : null;

class TitleMetadata {
  const TitleMetadata({this.names = const [], this.imdb, this.tmdb});
  final List<String> names;
  final String? imdb;
  final Score? tmdb;

  factory TitleMetadata.parse(TmdbTitle title, Map data) {
    final names = <String, String>{};
    void add(Object? text) {
      if (text is! String || text.trim().isEmpty) return;
      final key = normalName(text);
      if (key.isNotEmpty) names.putIfAbsent(key, text.trim);
    }

    add(title.original);
    add(title.title);
    final translations = data['translations'];
    final rows = translations is Map ? translations['translations'] : null;
    final alternative = data['alternative_titles'];
    final aliases = alternative is Map ? alternative['titles'] ?? alternative['results'] : null;
    for (final lang in ['uk', 'en']) {
      if (rows is List) {
        for (final row in rows.whereType<Map>()) {
          final item = row['data'];
          if (row['iso_639_1'] == lang && item is Map) add(item['title'] ?? item['name']);
        }
      }
    }
    if (aliases is List) {
      for (final region in ['UA', 'US', 'GB']) {
        for (final item in aliases.whereType<Map>()) {
          if (item['iso_3166_1'] == region) add(item['title']);
        }
      }
    }
    final links = data['external_ids'];
    return TitleMetadata(
      names: names.values.take(6).toList(),
      imdb: parseImdbId(
        data['imdb_id'] ?? (links is Map ? links['imdb_id'] : null),
      ),
      tmdb: _score(data['vote_average'], data['vote_count']) ?? _score(title.rating, null),
    );
  }
}

Score? parseImdb(String body, String id) {
  final data = jsonDecode(body);
  if (data is! Map) return null;
  final meta = data['meta'];
  if (meta is! Map || (meta['imdb_id'] ?? meta['id']) != id) return null;
  return _score(double.tryParse('${meta['imdbRating']}'), meta['votes']);
}

Future<Score?> imdbRating(Dio dio, String id, bool series, CancelSignal cancel) async {
  final type = series ? 'series' : 'movie';
  final response = await sourceRequest(
    dio, Uri.https('v3-cinemeta.strem.io', '/meta/$type/$id.json'), cancel: cancel,
  );
  if (response.statusCode == 404) return null;
  ensureSuccess(response);
  return parseImdb(responseText(response), id);
}
