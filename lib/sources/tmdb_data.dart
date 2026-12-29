import 'dart:convert';

import '../search/matching.dart';
import '../search/models.dart';
import 'catalog.dart';
import 'keywords.dart';
import 'release_source.dart';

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

/// Умови, на яких сервіс показує фільм, від найвигідніших.
enum WatchTerms {
  free('Безкоштовно', 'free'),
  ads('З рекламою', 'ads'),
  subscription('За підпискою', 'flatrate'),
  rent('Оренда', 'rent'),
  buy('Купівля', 'buy');

  const WatchTerms(this.label, this.field);
  final String label;

  /// Назва в TMDB.
  final String field;
}

typedef WatchService = ({int id, String name, Uri? logo, WatchTerms terms});

/// Де фільм легально доступний в Україні, за даними JustWatch.
/// [page] — сторінка TMDB з посиланнями на самі сервіси.
typedef WatchServices = ({Uri page, List<WatchService> services});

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
    keywords: readableKeywords(parseTmdbKeywords(body)),
    overview: overview.isEmpty ? null : overview,
    translated: overview.isNotEmpty,
  );
}

/// Сторінка добірки. У ній самі фільми або самі серіали, тип не вказано.
CatalogResults parseCatalogPage(String body, TitleKind kind) => (
  titles: _parse(body, 'results', (m) => _title(m, kind: kind)),
  hasMore: hasMorePages(body),
);

bool hasMorePages(String body) => switch (jsonDecode(body)) {
  // Далі п'ятисотої сторінки TMDB не віддає.
  {'page': final int page, 'total_pages': final int total} =>
    page < total && page < 500,
  _ => false,
};

/// Усі ключові слова зі сторінки фільму чи серіалу. Англійський опис
/// запитується без них.
List<TmdbTag> parseTmdbKeywords(String body) =>
    switch ((jsonDecode(body) as Map)['keywords']) {
      final Map<String, Object?> list => _parse(
        body,
        list.containsKey('results') ? 'results' : 'keywords',
        within: const ['keywords'],
        _tag,
      ),
      _ => const [],
    };

/// Знайдені за словом, англійською.
List<TmdbTag> parseTmdbKeywordSearch(String body) =>
    _parse(body, 'results', _tag);

TmdbTag? _tag(Map<String, Object?> m) => switch (m) {
  {'id': final int id, 'name': final String name} when name.isNotEmpty => (
    id: id,
    name: name,
  ),
  _ => null,
};

/// null — в Україні фільму ніде немає або TMDB про це не знає.
WatchServices? parseWatchServices(String body, {String country = 'UA'}) {
  final Object? found;
  try {
    found = switch (jsonDecode(body)) {
      {'watch/providers': {'results': final Map<String, Object?> countries}} =>
        countries[country],
      _ => null,
    };
  } on FormatException {
    throw const SourceException(SourceStatus.parseError);
  }
  if (found is! Map<String, Object?>) return null;
  final page = Uri.tryParse('${found['link']}');
  if (page == null || !page.isScheme('https')) return null;
  // Сервіс, який і показує за підпискою, і продає, стоїть один раз.
  final services = <int, WatchService>{};
  for (final terms in WatchTerms.values) {
    final list = found[terms.field];
    if (list is! List) continue;
    for (final item in list) {
      if (item case {
        'provider_id': final int id,
        'provider_name': final String name,
      }) {
        services.putIfAbsent(
          id,
          () => (
            id: id,
            name: name,
            logo: _image('w92', item['logo_path']),
            terms: terms,
          ),
        );
      }
    }
  }
  if (services.isEmpty) return null;
  return (page: page, services: services.values.toList());
}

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
