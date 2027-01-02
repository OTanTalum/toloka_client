import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../advisor/film_traits.dart';
import '../search/models.dart';
import '../search/title_group.dart';
import 'catalog.dart';
import 'keywords.dart';
import 'release_source.dart';
import 'request_queue.dart';
import 'source_http.dart';
import 'title_metadata.dart';
import 'tmdb_data.dart';

export 'tmdb_data.dart';

final _api = Uri.https('api.themoviedb.org', '/3/');

/// Записи порівнюють множини й вкладені поля за посиланням, а не за вмістом.
class CatalogRequest {
  const CatalogRequest(this.title);

  final TmdbTitle title;

  @override
  bool operator ==(Object other) =>
      other is CatalogRequest &&
      other.title.kind == title.kind &&
      other.title.id == title.id;

  @override
  int get hashCode => Object.hash(title.kind, title.id);
}

/// Каталог TMDB: зображення, описи, жанри, актори, знімальна група та їхні фільми.
class Tmdb {
  Tmdb(Dio dio, String key, {Duration gap = const Duration(milliseconds: 150)})
    : _queue = RequestQueue(
        (path, cancel) => _load(dio, key, Uri.parse(path), cancel),
        gap: gap,
      ),
      _films = List.generate(
        3,
        (_) => RequestQueue(
          (path, cancel) async {
            final body = await _load(dio, key, Uri.parse(path), cancel);
            if (path.endsWith(_externalIds)) {
              return (imdb: parseImdbId((jsonDecode(body) as Map)['imdb_id']));
            }
            return parseFilmTraits(
              body,
              path.startsWith('tv/') ? TitleKind.series : TitleKind.film,
            );
          },
          gap: gap,
          // Один підбір бере близько ста фільмів, а ознаки займають мало.
          limit: 1000,
        ),
      );

  /// Відповіді за адресою без ключа. TMDB просить не перевищувати
  /// приблизно 40 запитів за секунду, черга з паузою робить не більше семи.
  final RequestQueue<String> _queue;

  /// Радник і сортування за IMDb беруть десятки фільмів за раз, тому тут
  /// лишаються тільки ознаки або номер IMDb, а не цілі відповіді, і черг кілька. Разом із [_queue] вони
  /// роблять до 28 запитів за секунду.
  final List<RequestQueue<Object>> _films;

  static const _externalIds = '/external_ids';

  /// Порожній результат — фільму немає або збіг непевний.
  /// Збій передає [SourceException].
  Future<Artwork> findArtwork(
    TitleGroup group, {
    required CancelSignal cancel,
  }) async => (await _find(group, cancel))?.artwork ?? noArtwork;

  /// Головні актори, для серіалу — за всі сезони.
  Future<List<TmdbPerson>> findCast(
    TitleGroup group, {
    required CancelSignal cancel,
  }) async {
    final title = await _find(group, cancel, urgent: true);
    if (title == null) return const [];
    return parseTmdbCast(await _page(title, cancel));
  }

  /// Режисери та інші ключові люди знімальної групи, див. [CrewJob].
  Future<List<TmdbPerson>> findCrew(
    TitleGroup group, {
    required CancelSignal cancel,
  }) async {
    final title = await _find(group, cancel, urgent: true);
    if (title == null) return const [];
    return parseTmdbCrew(await _page(title, cancel));
  }

  /// Жанри, оцінка й, за потреби, ключові слова знайденого на трекерах.
  /// null — фільму немає або збіг непевний.
  Future<CatalogFacts?> findFacts(
    TitleGroup group, {
    required bool keywords,
    required CancelSignal cancel,
  }) async {
    final title = await _find(group, cancel);
    if (title == null) return null;
    return (
      genres: title.genres,
      rating: title.rating,
      // Та сама відповідь знадобиться сторінці фільму.
      keywords: keywords
          ? await titleKeywords(title, cancel: cancel)
          : const <int>{},
    );
  }

  /// Ключові слова за початком англійського слова.
  Future<List<TmdbTag>> searchKeywords(
    String query, {
    required CancelSignal cancel,
  }) async => [
    for (final (:id, :name) in parseTmdbKeywordSearch(
      await _get('search/keyword', {'query': query}, cancel, urgent: true),
    ))
      (id: id, name: ukrainianKeywords[id] ?? name),
  ];

  /// Що TMDB радить подивитися після цього фільму чи серіалу.
  Future<List<TmdbTitle>> findRecommendations(
    TitleGroup group, {
    required CancelSignal cancel,
  }) async {
    final title = await _find(group, cancel, urgent: true);
    if (title == null) return const [];
    return parseTmdbRecommendations(await _page(title, cancel));
  }

  /// Жанри й опис українською. Якщо українського опису немає — англійський.
  /// null — фільму немає або збіг непевний.
  Future<TmdbDetails?> findDetails(
    TitleGroup group, {
    required CancelSignal cancel,
  }) async {
    final title = await _find(group, cancel, urgent: true);
    if (title == null) return null;
    final found = parseTmdbDetails(await _page(title, cancel));
    if (found.overview != null) return found;
    String? english;
    try {
      english = parseTmdbDetails(
        await _get(
          _path(title),
          const {},
          cancel,
          language: 'en-US',
          urgent: true,
        ),
      ).overview;
    } on SourceException {
      // Жанри вже є, показати їх варто й без опису.
    }
    return (
      genres: found.genres,
      keywords: found.keywords,
      overview: english,
      translated: false,
    );
  }

  /// Опис, жанри, ключові слова, люди й рекомендації однією відповіддю;
  /// черга її пам'ятає.
  Future<String> _page(
    TmdbTitle title,
    CancelSignal cancel, {
    bool urgent = true,
  }) => _get(
    _path(title),
    {'append_to_response': '${_credits(title.kind)},keywords,recommendations,alternative_titles,external_ids,translations'},
    cancel,
    urgent: urgent,
  );

  Future<Map<String, dynamic>> titleMetadata(TmdbTitle title, CancelSignal cancel) async =>
      jsonDecode(await _page(title, cancel)) as Map<String, dynamic>;

  static String _path(TmdbTitle title) => '${_type(title.kind)}/${title.id}';

  static String _type(TitleKind kind) =>
      kind == TitleKind.series ? 'tv' : 'movie';

  static String _credits(TitleKind kind) =>
      kind == TitleKind.series ? 'aggregate_credits' : 'credits';

  /// [crew] — роботи у знімальній групі, а не ролі.
  Future<List<TmdbRole>> filmography(
    int person, {
    bool crew = false,
    required CancelSignal cancel,
  }) async => parseTmdbFilmography(
    await _get(
      'person/$person/combined_credits',
      const {},
      cancel,
      urgent: true,
    ),
    crew: crew,
  );

  /// Фільм із каталогу для збереженої на пристрої групи.
  Future<TmdbTitle?> findTitle(
    TitleGroup group, {
    required CancelSignal cancel,
  }) => _find(group, cancel);

  /// Кандидати радника за умовами `discover`.
  Future<List<FilmCandidate>> discoverFilms(
    TitleKind kind,
    Map<String, String> parameters, {
    required CancelSignal cancel,
  }) async => parseFilmList(
    await _get('discover/${_type(kind)}', parameters, cancel, urgent: true),
    kind,
  );

  /// Випадкова сторінка `discover`, не далі [_randomPages].
  Future<List<TmdbTitle>> randomTitles(
    TitleKind kind,
    Map<String, String> parameters, {
    required Random random,
    required CancelSignal cancel,
  }) async {
    Future<String> load(int page) => _get(
      'discover/${_type(kind)}',
      {...parameters, 'page': '$page'},
      cancel,
      urgent: true,
    );
    // Скільки сторінок усього, каже лише відповідь.
    final first = await load(1);
    final total = switch (jsonDecode(first)) {
      {'total_pages': final int total} => total,
      _ => 1,
    };
    final page = 1 + random.nextInt(total.clamp(1, _randomPages));
    return parseCatalogPage(page == 1 ? first : await load(page), kind).titles;
  }

  static const _randomPages = 25;

  /// Що TMDB радить до фільму чи серіалу. Тип завжди той самий.
  Future<List<FilmCandidate>> similarFilms(
    TmdbTitle title, {
    required CancelSignal cancel,
  }) async => parseFilmList(
    await _get(
      '${_path(title)}/recommendations',
      const {},
      cancel,
      urgent: true,
    ),
    title.kind,
  );

  /// Те саме сторінками, перша має номер 1.
  Future<CatalogResults> similarTitles(
    TmdbTitle title, {
    int page = 1,
    required CancelSignal cancel,
  }) async => parseCatalogPage(
    await _get('${_path(title)}/recommendations', {
      if (page > 1) 'page': '$page',
    }, cancel),
    title.kind,
  );

  /// Ознаки, за якими радник порівнює фільм чи серіал з іншими.
  Future<FilmTraits> filmTraits(
    TmdbTitle title, {
    required CancelSignal cancel,
  }) async =>
      await _films[title.id % _films.length].get(
            '${Uri(path: _path(title), queryParameters: {'append_to_response': 'keywords,credits', 'language': 'uk-UA'})}',
            cancel,
          )
          as FilmTraits;

  /// null — TMDB не знає номера цього фільму в IMDb.
  Future<String?> imdbId(
    TmdbTitle title, {
    required CancelSignal cancel,
  }) async {
    final found = await _films[title.id % _films.length].get(
      '${_path(title)}$_externalIds',
      cancel,
    );
    return (found as ({String? imdb})).imdb;
  }

  /// Фільми й серіали за назвою: список росте з кожною сторінкою.
  Stream<List<TmdbTitle>> searchTitles(
    String query, {
    required CancelSignal cancel,
  }) async* {
    const maxPages = 3;
    final found = <(TitleKind, int), TmdbTitle>{};
    // Рік у запиті TMDB вважає частиною назви й нічого не знаходить. Але
    // спершу шукаємо як є: «Той, що біжить по лезу 2049» має число в назві.
    final dated = RegExp(r'^(.+?)\s+\(?((?:19|20)\d\d)\)?$').firstMatch(query);
    final attempts = <({String name, int? year})>[
      (name: query, year: null),
      if (dated != null) (name: dated[1]!, year: int.parse(dated[2]!)),
    ];
    for (final (:name, :year) in attempts) {
      for (var page = 1; page <= maxPages; page++) {
        final body = await _get(
          'search/multi',
          {'query': name, if (page > 1) 'page': '$page'},
          cancel,
          urgent: true,
        );
        for (final title in parseTmdbSearch(body)) {
          if (year != null && title.year != year) continue;
          found.putIfAbsent((title.kind, title.id), () => title);
        }
        if (found.isNotEmpty) yield List.unmodifiable(found.values);
        if (!hasMorePages(body)) break;
      }
      if (found.isNotEmpty) return;
    }
    yield const [];
  }

  Future<ReleaseDates> releaseDates(
    TmdbTitle film, {
    required CancelSignal cancel,
  }) async => parseReleaseDates(
    await _get('movie/${film.id}/release_dates', const {}, cancel),
  );

  /// Свіжі назва, дата й постер.
  Future<TmdbTitle?> refresh(
    TmdbTitle title, {
    required CancelSignal cancel,
  }) async => parseTmdbTitle(
    (jsonDecode(await _get(_path(title), const {}, cancel)) as Map).cast(),
    title.kind,
  );

  /// Фільм чи серіал за номером.
  Future<TmdbTitle?> titleById(
    TitleKind kind,
    int id, {
    required CancelSignal cancel,
  }) async => parseTmdbTitle(
    (jsonDecode(
              await _get('${_type(kind)}/$id', const {}, cancel, urgent: true),
            )
            as Map)
        .cast(),
    kind,
  );

  /// Номери ключових слів фільму чи серіалу.
  Future<Set<int>> titleKeywords(
    TmdbTitle title, {
    required CancelSignal cancel,
  }) async => {
    for (final tag in parseTmdbKeywords(
      await _page(title, cancel, urgent: false),
    ))
      tag.id,
  };

  /// Сторінка добірки за [query], перша має номер 1.
  Future<CatalogResults> discover(
    CatalogQuery query, {
    int page = 1,
    required CancelSignal cancel,
  }) async => query.trending
      ? await trending(query.kind, page: page, cancel: cancel)
      : parseCatalogPage(
          await _get(
            'discover/${_type(query.kind)}',
            {...query.parameters(DateTime.now()), 'page': '$page'},
            cancel,
            urgent: true,
          ),
          query.kind,
        );

  /// Найпопулярніше за тиждень, від першого місця. Без постера плитка нічого
  /// не каже про незнайомий фільм.
  Future<CatalogResults> trending(
    TitleKind kind, {
    int page = 1,
    required CancelSignal cancel,
  }) async {
    final (:titles, :hasMore) = parseCatalogPage(
      await _get(
        'trending/${_type(kind)}/week',
        {if (page > 1) 'page': '$page'},
        cancel,
        urgent: true,
      ),
      kind,
    );
    return (
      titles: [
        for (final title in titles)
          if (title.artwork.poster != null) title,
      ],
      hasMore: hasMore,
    );
  }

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
    String language = 'uk-UA',
    bool urgent = false,
  }) => _queue.get(
    '${Uri(path: path, queryParameters: {...parameters, 'language': language})}',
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
