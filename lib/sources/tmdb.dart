import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../advisor/film_traits.dart';
import '../search/matching.dart';
import '../search/models.dart';
import '../search/title_group.dart';
import 'catalog.dart';
import 'keywords.dart';
import 'release_source.dart';
import 'request_queue.dart';
import 'source_http.dart';

final _api = Uri.https('api.themoviedb.org', '/3/');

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
          (path, cancel) async => parseFilmTraits(
            await _load(dio, key, Uri.parse(path), cancel),
            path.startsWith('tv/') ? TitleKind.series : TitleKind.film,
          ),
          gap: gap,
          // Один підбір бере близько ста фільмів, а ознаки займають мало.
          limit: 1000,
        ),
      );

  /// Відповіді за адресою без ключа. TMDB просить не перевищувати
  /// приблизно 40 запитів за секунду, черга з паузою робить не більше семи.
  final RequestQueue<String> _queue;

  /// Радник бере десятки фільмів за раз, тому пам'ятає лише потрібні йому
  /// ознаки, а не цілі відповіді, і має кілька черг. Разом із [_queue] вони
  /// роблять до 28 запитів за секунду.
  final List<RequestQueue<FilmTraits>> _films;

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
    for (final (:id, :name) in _parse(
      await _get('search/keyword', {'query': query}, cancel, urgent: true),
      'results',
      _tag,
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
    {'append_to_response': '${_credits(title.kind)},keywords,recommendations'},
    cancel,
    urgent: urgent,
  );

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

  /// Ознаки, за якими радник порівнює фільм чи серіал з іншими.
  Future<FilmTraits> filmTraits(
    TmdbTitle title, {
    required CancelSignal cancel,
  }) => _films[title.id % _films.length].get(
    '${Uri(path: _path(title), queryParameters: {'append_to_response': 'keywords,credits', 'language': 'uk-UA'})}',
    cancel,
  );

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
        if (!_hasMore(body)) break;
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
  }) async => _title(
    (jsonDecode(await _get(_path(title), const {}, cancel)) as Map).cast(),
    kind: title.kind,
  );

  /// Номери ключових слів фільму чи серіалу.
  Future<Set<int>> titleKeywords(
    TmdbTitle title, {
    required CancelSignal cancel,
  }) async => {
    for (final tag in _keywords(await _page(title, cancel, urgent: false)))
      tag.id,
  };

  /// Сторінка добірки за [query], перша має номер 1.
  Future<CatalogResults> discover(
    CatalogQuery query, {
    int page = 1,
    required CancelSignal cancel,
  }) async => parseCatalogPage(
    await _get(
      'discover/${_type(query.kind)}',
      {...query.parameters(DateTime.now()), 'page': '$page'},
      cancel,
      urgent: true,
    ),
    query.kind,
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

/// Фільм або серіал із каталогу. [names] — нормалізовані, для порівняння.
typedef TmdbTitle = ({
  int id,
  TitleKind kind,
  String title,
  String original,
  Set<String> names,
  int? year,

  /// Перший показ; у списках без країни, тож в Україні дата може бути інша.
  DateTime? released,
  Artwork artwork,
  Set<int> genres,

  /// null — оцінок замало, щоб їм довіряти.
  double? rating,
});

/// Те, чого трекери не знають про фільм.
typedef CatalogFacts = ({Set<int> genres, double? rating, Set<int> keywords});

/// Жанр або ключове слово.
typedef TmdbTag = ({int id, String name});

/// [translated] — опис українською.
typedef TmdbDetails = ({
  List<TmdbTag> genres,

  /// Уже відібрані й перекладені, див. [readableKeywords].
  List<TmdbTag> keywords,
  String? overview,
  bool translated,
});

/// Актор або учасник знімальної групи.
typedef TmdbPerson = ({
  int id,
  String name,

  /// Персонаж, а для [crew] — посади.
  String? role,
  Uri? photo,
  bool crew,
});

/// Фільм людини. [role] — як у [TmdbPerson].
typedef TmdbRole = ({TmdbTitle title, String? role});

/// Ключові посади знімальної групи, від найважливішої.
enum CrewJob {
  director('режисер', {'Director'}),
  creator('автор серіалу', {'Creator'}),
  writer('сценарист', {'Screenplay', 'Writer', 'Teleplay'}),
  novelist('автор книги', {'Novel', 'Book'}),
  camera('оператор', {'Director of Photography'}),
  music('композитор', {'Original Music Composer'}),
  producer('продюсер', {'Producer'});

  const CrewJob(this.label, this.names);
  final String label;

  /// Назви в TMDB.
  final Set<String> names;

  static CrewJob? of(Object? name) =>
      values.where((job) => job.names.contains(name)).firstOrNull;

  /// «Режисер, сценарист».
  static String describe(Iterable<CrewJob> jobs) {
    final text = [
      for (final job in values)
        if (jobs.contains(job)) job.label,
    ].join(', ');
    return text[0].toUpperCase() + text.substring(1);
  }
}

List<TmdbTitle> parseTmdbSearch(String body) => _parse(body, 'results', _title);

TmdbDetails parseTmdbDetails(String body) {
  final genres = _parse(body, 'genres', _tag);
  final overview = switch ((jsonDecode(body) as Map)['overview']) {
    final String text => text.trim(),
    _ => '',
  };
  return (
    genres: genres,
    keywords: readableKeywords(_keywords(body)),
    overview: overview.isEmpty ? null : overview,
    translated: overview.isNotEmpty,
  );
}

/// Сторінка добірки. У ній самі фільми або самі серіали, тип не вказано.
CatalogResults parseCatalogPage(String body, TitleKind kind) => (
  titles: _parse(body, 'results', (m) => _title(m, kind: kind)),
  hasMore: _hasMore(body),
);

bool _hasMore(String body) => switch (jsonDecode(body)) {
  // Далі п'ятисотої сторінки TMDB не віддає.
  {'page': final int page, 'total_pages': final int total} =>
    page < total && page < 500,
  _ => false,
};

/// Усі ключові слова зі сторінки фільму чи серіалу. Англійський опис
/// запитується без них.
List<TmdbTag> _keywords(String body) =>
    switch ((jsonDecode(body) as Map)['keywords']) {
      final Map<String, Object?> list => _parse(
        body,
        list.containsKey('results') ? 'results' : 'keywords',
        within: const ['keywords'],
        _tag,
      ),
      _ => const [],
    };

TmdbTag? _tag(Map<String, Object?> m) => switch (m) {
  {'id': final int id, 'name': final String name} when name.isNotEmpty => (
    id: id,
    name: name,
  ),
  _ => null,
};

/// Актори зі сторінки фільму або серіалу.
List<TmdbPerson> parseTmdbCast(String body) {
  const limit = 20;
  return _parse(body, 'cast', within: const ['credits', 'aggregate_credits'], (
    m,
  ) {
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
        role: character.isEmpty ? null : character,
        photo: _image('h632', m['profile_path']),
        crew: false,
      );
    }
    return null;
  }).take(limit).toList();
}

/// Знімальна група зі сторінки фільму або серіалу: спершу режисери. Людина
/// з кількома посадами трапляється один раз.
List<TmdbPerson> parseTmdbCrew(String body) {
  // Серіал має десятки режисерів і сценаристів, досить головних.
  const perJob = 5;
  final people = <int, ({String name, Uri? photo})>{};
  // Посада → людина → скільки серій; для фільму завжди 0.
  final jobs = {for (final job in CrewJob.values) job: <int, int>{}};

  void add(Map<String, Object?> m, Object? jobName, Object? episodes) {
    final job = CrewJob.of(jobName);
    if (job == null) return;
    if (m case {'id': final int id, 'name': final String name}) {
      people.putIfAbsent(
        id,
        () => (name: name, photo: _image('h632', m['profile_path'])),
      );
      final count = episodes is int ? episodes : 0;
      jobs[job]!.update(id, (n) => n + count, ifAbsent: () => count);
    }
  }

  final crew = _parse(
    body,
    'crew',
    within: const ['credits', 'aggregate_credits'],
    (m) => m,
  );
  for (final m in crew) {
    add(m, m['job'], null);
    // Серіал перелічує посади за всі сезони.
    if (m['jobs'] case final List<Object?> all) {
      for (final job in all.whereType<Map<String, Object?>>()) {
        add(m, job['job'], job['episode_count']);
      }
    }
  }
  if ((jsonDecode(body) as Map)['created_by'] case final List<Object?> all) {
    for (final m in all.whereType<Map<String, Object?>>()) {
      add(m, 'Creator', null);
    }
  }

  final held = <int, Set<CrewJob>>{};
  for (final MapEntry(key: job, value: counts) in jobs.entries) {
    // Порядок TMDB зберігається для однакової кількості серій.
    final ids = counts.keys.indexed.toList()
      ..sort((a, b) {
        final byEpisodes = counts[b.$2]!.compareTo(counts[a.$2]!);
        return byEpisodes != 0 ? byEpisodes : a.$1.compareTo(b.$1);
      });
    for (final (_, id) in ids.take(perJob)) {
      held.putIfAbsent(id, () => {}).add(job);
    }
  }
  return [
    for (final MapEntry(key: id, value: jobs) in held.entries)
      (
        id: id,
        name: people[id]!.name,
        role: CrewJob.describe(jobs),
        photo: people[id]!.photo,
        crew: true,
      ),
  ];
}

/// Без постера плитка нічого не каже про незнайомий фільм.
List<TmdbTitle> parseTmdbRecommendations(String body) => [
  for (final title in _parse(
    body,
    'results',
    within: const ['recommendations'],
    _title,
  ))
    if (title.artwork.poster != null) title,
];

/// Спершу найвідоміше. Без ток-шоу, новин і появ у ролі самого себе.
/// [crew] — роботи на посадах із [CrewJob] замість ролей.
List<TmdbRole> parseTmdbFilmography(String body, {bool crew = false}) {
  const talkAndNews = {10763, 10767};
  final self = RegExp(r'^(?:self|himself|herself)\b', caseSensitive: false);
  final jobs = <(TitleKind, int), Set<CrewJob>>{};
  final seen = <(TitleKind, int)>{};
  final works = _parse(body, crew ? 'crew' : 'cast', (m) {
    final title = _title(m);
    final genres = m['genre_ids'];
    if (title == null || (genres is List && genres.any(talkAndNews.contains))) {
      return null;
    }
    final key = (title.kind, title.id);
    final character = m['character'] is String ? m['character']! as String : '';
    if (crew) {
      final job = CrewJob.of(m['job']);
      if (job == null) return null;
      jobs.putIfAbsent(key, () => {}).add(job);
    } else if (self.hasMatch(character)) {
      return null;
    }
    if (!seen.add(key)) return null;
    final votes = m['vote_count'];
    return (
      title: title,
      character: character.isEmpty ? null : character,
      votes: votes is num ? votes : 0,
    );
  })..sort((a, b) => b.votes.compareTo(a.votes));
  return [
    for (final (:title, :character, votes: _) in works)
      (
        title: title,
        role: crew
            ? CrewJob.describe(jobs[(title.kind, title.id)]!)
            : character,
      ),
  ];
}

/// Елементи списку [field]; ті, з яких [read] нічого не взяв, пропускаються.
/// Список лежить у першому наявному з об'єктів [within], якщо їх указано.
List<T> _parse<T extends Object>(
  String body,
  String field,
  T? Function(Map<String, Object?> item) read, {
  List<String> within = const [],
}) {
  try {
    final root = jsonDecode(body) as Map;
    final parent = within.isEmpty
        ? root
        : within.map((name) => root[name]).nonNulls.first as Map;
    final items = parent[field] as List;
    return [
      for (final item in items)
        if (item is Map<String, Object?>) ?read(item),
    ];
  } on FormatException {
    throw const SourceException(SourceStatus.parseError);
  } on TypeError {
    throw const SourceException(SourceStatus.parseError);
  } on StateError {
    throw const SourceException(SourceStatus.parseError);
  }
}

/// Фільм або серіал із відповіді, де тип не вказано.
TmdbTitle? parseTmdbTitle(Map<String, Object?> m, TitleKind kind) =>
    _title(m, kind: kind);

/// [kind] — тип, якщо відповідь його не вказує.
TmdbTitle? _title(Map<String, Object?> m, {TitleKind? kind}) {
  kind ??= switch (m['media_type']) {
    'movie' => TitleKind.film,
    'tv' => TitleKind.series,
    _ => null,
  };
  const minVotes = 20;
  final votes = m['vote_count'];
  final id = m['id'];
  final title = m['title'] ?? m['name'];
  final original = m['original_title'] ?? m['original_name'] ?? title;
  final date = m['release_date'] ?? m['first_air_date'];
  if (kind == null || id is! int || title is! String || original is! String) {
    return null;
  }
  return (
    id: id,
    kind: kind,
    title: title,
    original: original,
    names: {normalName(title), normalName(original)},
    year: _year(date),
    released: date is String ? DateTime.tryParse(date) : null,
    artwork: (
      poster: _image('w500', m['poster_path']),
      wide: _image('w1280', m['backdrop_path']),
    ),
    genres: switch (m['genre_ids']) {
      final List<Object?> ids => ids.whereType<int>().toSet(),
      _ => const {},
    },
    rating: switch (m['vote_average']) {
      final num rating when votes is num && votes >= minVotes =>
        rating.toDouble(),
      _ => null,
    },
  );
}

/// Для збереження на пристрої: ті самі поля, що й у відповіді TMDB.
Map<String, Object?> tmdbTitleToJson(TmdbTitle t) => {
  'id': t.id,
  'media_type': t.kind == TitleKind.series ? 'tv' : 'movie',
  'title': t.title,
  'original_title': t.original,
  'release_date':
      t.released?.toIso8601String().substring(0, 10) ?? t.year?.toString(),
  'poster_path': ?_imagePath(t.artwork.poster),
  'backdrop_path': ?_imagePath(t.artwork.wide),
  'genre_ids': [...t.genres],
};

TmdbTitle? tmdbTitleFromJson(Map<String, Object?> json) => _title(json);

String? _imagePath(Uri? url) =>
    url == null ? null : '/${url.pathSegments.last}';

/// Дати виходу фільму. [cinema] — в Україні, а якщо її немає, найперша у світі.
typedef ReleaseDates = ({DateTime? cinema, DateTime? digital});

ReleaseDates parseReleaseDates(String body) {
  // Типи TMDB: 2 — обмежений прокат, 3 — прокат, 4 — цифровий, 5 — диски.
  DateTime? first(Set<int> types, {String? country}) {
    final dates = [
      for (final dates in _parse(
        body,
        'results',
        (m) => country == null || m['iso_3166_1'] == country
            ? m['release_dates'] as List?
            : null,
      ))
        for (final date in dates.whereType<Map<String, Object?>>())
          if (types.contains(date['type']))
            ?DateTime.tryParse('${date['release_date']}'),
    ]..sort();
    return dates.firstOrNull;
  }

  return (
    cinema: first({2, 3}, country: 'UA') ?? first({2, 3}),
    digital: first({4, 5}),
  );
}

/// Скільки фільм може йти в кіно, доки з'явиться онлайн.
const cinemaRun = Duration(days: 60);

/// Чому фільму немає на трекерах.
enum MissingReason {
  upcoming('Ще не вийшов'),
  cinema('Ще в кіно'),
  none('Немає');

  const MissingReason(this.label);
  final String label;

  /// [dates] — null, якщо вони невідомі.
  static MissingReason of(TmdbTitle title, ReleaseDates? dates, DateTime now) {
    final released = title.released;
    final cinema = dates?.cinema;
    if ((cinema ?? released)?.isAfter(now) ?? false) return upcoming;
    final digital = dates?.digital;
    final running =
        cinema != null &&
        now.difference(cinema) < cinemaRun &&
        (digital == null || digital.isAfter(now));
    return running ? MissingReason.cinema : none;
  }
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
