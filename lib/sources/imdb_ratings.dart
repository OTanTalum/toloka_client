import 'package:dio/dio.dart';

import '../search/models.dart';
import 'release_source.dart';
import 'request_queue.dart';
import 'title_metadata.dart';
import 'tmdb.dart';

/// Оцінки IMDb. Сортуванню потрібні десятки за раз, тож черг кілька,
/// а відповіді спільні зі сторінкою фільму.
class ImdbRatings {
  ImdbRatings(Dio dio, {Duration gap = const Duration(milliseconds: 100)})
    : _queues = List.generate(
        3,
        (_) => RequestQueue(
          (path, cancel) async {
            final [type, id] = path.split('/');
            return (score: await imdbRating(dio, id, type == 'series', cancel));
          },
          gap: gap,
          limit: 1000,
        ),
      );

  final List<RequestQueue<({Score? score})>> _queues;

  /// null — оцінки ще немає. Збій передає [SourceException].
  Future<Score?> byId(
    String id, {
    required bool series,
    required CancelSignal cancel,
  }) async {
    final queue = _queues[int.parse(id.substring(2)) % _queues.length];
    return (await queue.get('${series ? 'series' : 'movie'}/$id', cancel))
        .score;
  }

  /// Оцінка фільму з каталогу; номер IMDb дає TMDB.
  Future<Score?> find(
    Tmdb tmdb,
    TmdbTitle title, {
    required CancelSignal cancel,
  }) async {
    final id = await tmdb.imdbId(title, cancel: cancel);
    return id == null
        ? null
        : byId(id, series: title.kind == TitleKind.series, cancel: cancel);
  }

  /// Оцінки всіх [titles]. Чого дізнатися не вдалося, того немає у відповіді;
  /// якщо не вдалося нічого — [SourceException], бо порядок був би хибний.
  Future<Map<CatalogRequest, double>> findAll(
    Tmdb tmdb,
    List<TmdbTitle> titles, {
    required CancelSignal cancel,
  }) async {
    final found = <CatalogRequest, double>{};
    SourceException? failure;
    var answered = false;
    await Future.wait([
      for (final title in titles)
        () async {
          try {
            final score = await find(tmdb, title, cancel: cancel);
            answered = true;
            if (score != null) found[CatalogRequest(title)] = score.value;
          } on SourceException catch (error) {
            failure = error;
          }
        }(),
    ]);
    if (failure case final failure? when !answered) throw failure;
    return found;
  }
}
