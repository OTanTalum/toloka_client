import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/known_searches.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/availability.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/storage/database.dart';
import 'package:toloka_client/storage/library_store.dart';

TmdbTitle catalog(
  String title,
  String? date, {
  String? original,
  bool series = false,
}) => parseTmdbSearch(
  jsonEncode({
    'results': [
      {
        'id': title.length,
        'media_type': series ? 'tv' : 'movie',
        'title': title,
        'original_title': original ?? title,
        'release_date': date,
      },
    ],
  }),
).single;

class FakeSite extends DemoSource {
  FakeSite(this.id, this.titles, {this.next});

  @override
  final String id;
  List<String> titles;
  final String? next;
  SourceStatus? failure;
  final queries = <String>[];

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    queries.add(query.title);
    if (failure case final status?) throw SourceException(status);
    return SourcePage([
      for (final (i, title) in titles.indexed)
        describeRelease(
          id: '$i',
          source: id,
          title: title,
          sourceUrl: Uri.https('a.test'),
        ),
    ], nextCursor: next);
  }
}

/// Відповідає, лише коли дозволить тест.
class _Stuck extends FakeSite {
  _Stuck(String id) : super(id, []);
  final answer = Completer<SourcePage>();

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) {
    queries.add(query.title);
    return answer.future;
  }
}

/// Архів старого кіно: без входу, але лише до 1930 року.
class OldFilms extends FakeSite implements PartialSource {
  OldFilms(List<String> titles) : super('old', titles);

  @override
  bool mayHave({required TitleKind kind, required int year}) => year <= 1930;
}

Matcher failsWith(SourceStatus status) =>
    throwsA(isA<SourceException>().having((e) => e.status, 'status', status));

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  AvailabilityFinder finder(List<ReleaseSource> sources) => AvailabilityFinder(
    LibraryStore(db),
    sources,
    gap: Duration.zero,
    settle: Duration.zero,
  );
  Future<Set<String>?> find(AvailabilityFinder finder, TmdbTitle title) async =>
      (await finder.find(
        title,
        cancel: CancelSignal(),
      ))?.releases.map((r) => r.title).toSet();

  test('порожній кеш плитки не приховує торент на додатковому сайті', () async {
    final title = catalog('Sex-Positive', '2024-01-01');
    final primary = finder([FakeSite('base', [])]);
    expect(await find(primary, title), isNull);
    final site = FakeSite('exampleA', ['Секс позитивні / Sex-Positive (2024) 1080p']);
    final match = await finder([site]).findOnOpen(
      title,
      primary: primary.find(title, cancel: CancelSignal()),
      cancel: CancelSignal(),
    );
    expect(match?.releases.single.source, 'exampleA');
    expect(site.queries.first, 'Sex Positive');
    expect(await find(primary, title), hasLength(1));
    final base = FakeSite('base', []);
    final disabled = AvailabilityFinder(
      LibraryStore(db), [base],
      enabledSources: {'base'},
      gap: Duration.zero,
      settle: Duration.zero,
    );
    expect(await find(disabled, title), isNull);
    expect(base.queries, isNotEmpty);
  });

  test('збій додаткового сайту не означає відсутності роздачі', () async {
    final site = FakeSite('exampleA', [])..failure = SourceStatus.blocked;
    await expectLater(
      finder([site]).findOnOpen(
        catalog('Sintel', '2010-01-01'),
        primary: Future.value(null),
        cancel: CancelSignal(),
      ),
      failsWith(SourceStatus.blocked),
    );
  });

  final dune = catalog(
    'Дюна: Частина друга',
    '2024-02-27',
    original: 'Dune: Part Two',
  );

  test('знайдене на першому сайті не шукається на другому', () async {
    final a = FakeSite('a', ['Дюна: Частина друга / Dune Part Two (2024) 4K']);
    final b = FakeSite('b', []);
    expect(await find(finder([a, b]), dune), hasLength(1));
    expect(a.queries, ['Dune Part Two']);
    expect(b.queries, isEmpty);
    // Відповідь збережено, новий запуск не питає сайтів.
    expect(await find(finder([a, b]), dune), hasLength(1));
    expect(a.queries, hasLength(1));
  });

  test('повільний сайт не затримує відповіді наступного', () async {
    final slow = _Stuck('a');
    final quick = FakeSite('b', ['Dune: Part Two (2024) 1080p']);
    final service = AvailabilityFinder(
      LibraryStore(db),
      [slow, quick],
      gap: Duration.zero,
      settle: Duration.zero,
      headStart: const Duration(milliseconds: 10),
    );
    // Другий фільм стоїть у черзі повільного сайту й запиту йому не коштує.
    final films = [dune, catalog('Dune: Part Two', '2024-01-01')];
    final found = await Future.wait([
      for (final film in films) find(service, film),
    ]);
    expect(found, everyElement(hasLength(1)));
    slow.answer.complete(const SourcePage([]));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(slow.queries, hasLength(1));
  });

  test('книжка, інший рік, інший тип і схожа назва не підходять', () async {
    final site = FakeSite('a', [
      'Dune: Part Two (2024) FB2',
      'Dune: Part Two (1984) 1080p',
      'Dune: Part Two S01 (2024) 1080p',
      'Dune: Part Two Making Of (2024) 1080p',
    ]);
    expect(await find(finder([site]), dune), isNull);
    expect(await find(finder([site]), dune), isNull);
    // Обидві назви, але лише раз.
    expect(site.queries, ['Dune Part Two', 'Дюна Частина друга']);
  });

  test('відсутність давнього фільму пам’ятається довше', () async {
    final store = LibraryStore(db);
    final year = DateTime.now().year;
    final old = catalog('Old', '${year - 3}-01-01');
    final recent = catalog('Recent', '$year-01-01');
    Future<bool> remembered(TmdbTitle title, int days) async {
      await store.saveAvailability(title, const []);
      await db
          .update(db.cachedLists)
          .write(
            CachedListsCompanion(
              fetchedAt: Value(DateTime.now().subtract(Duration(days: days))),
            ),
          );
      return await store.availability(title) != null;
    }

    expect(await remembered(old, 10), isTrue);
    expect(await remembered(old, 15), isFalse);
    expect(await remembered(recent, 2), isTrue);
    expect(await remembered(recent, 10), isFalse);
  });

  test('«Перевірити ще раз» питає сайт знову', () async {
    final site = FakeSite('a', []);
    final service = finder([site]);
    expect(await find(service, dune), isNull);
    site.titles = ['Dune: Part Two (2024) 1080p'];
    expect(await find(service, dune), isNull);
    await service.forget(dune);
    expect(await find(service, dune), hasLength(1));
    expect(site.queries, hasLength(3));
  });

  test('назву, яку щойно шукали, сайт не питають удруге', () async {
    final site = FakeSite('a', []);
    final known = KnownSearches()..add('a', 'дюна', const []);
    final service = AvailabilityFinder(
      LibraryStore(db),
      [site],
      gap: Duration.zero,
      settle: Duration.zero,
      known: known,
    );
    expect(await find(service, dune), isNull);
    expect(site.queries, ['Dune Part Two']);
    // А «Перевірити ще раз» питає про обидві назви.
    await service.forget(dune);
    expect(await find(service, dune), isNull);
    expect(site.queries, hasLength(3));
  });

  test('довга видача без фільму не перевіряється щоразу', () async {
    final site = FakeSite('a', [], next: '2');
    await expectLater(
      find(finder([site]), dune),
      failsWith(SourceStatus.failed),
    );
    await expectLater(
      find(finder([site]), dune),
      failsWith(SourceStatus.failed),
    );
    expect(site.queries, hasLength(2));
    final service = finder([site]);
    await service.forget(dune);
    site.titles = ['Dune: Part Two (2024) 1080p'];
    expect(await find(service, dune), hasLength(1));
  });

  test('прогорнута плитка не коштує запиту', () async {
    final site = FakeSite('a', []);
    final cancel = CancelSignal();
    final result = AvailabilityFinder(LibraryStore(db), [
      site,
    ], gap: Duration.zero).find(dune, cancel: cancel);
    cancel.cancel();
    await expectLater(result, failsWith(SourceStatus.failed));
    expect(site.queries, isEmpty);
  });

  test('серіал упізнається й за пізнім сезоном', () async {
    final show = catalog('Shadows', '2019-01-01', series: true);
    final site = FakeSite('a', ['Shadows S03 2023 1080p']);
    expect(await find(finder([site]), show), hasLength(1));
    final remake = FakeSite('b', ['Shadows S01 2023 1080p']);
    await LibraryStore(db).clearAvailability();
    expect(await find(finder([remake]), show), isNull);
  });

  test('збій і неповна видача — невідомо, а не «немає»', () async {
    final empty = FakeSite('a', []);
    final broken = FakeSite('b', [])..failure = SourceStatus.timeout;
    await expectLater(
      find(finder([empty, broken]), dune),
      failsWith(SourceStatus.timeout),
    );
    await expectLater(
      find(
        finder([FakeSite('a', [], next: '2')]),
        catalog('Alien', '1979-05-25'),
      ),
      failsWith(SourceStatus.failed),
    );
    // Відповідь не збережено, тому після відновлення фільм знайдеться.
    broken
      ..failure = null
      ..titles = ['Dune: Part Two (2024) 1080p'];
    expect(await find(finder([empty, broken]), dune), hasLength(1));
  });

  test('непідключене джерело не заважає, без жодного — невідомо', () async {
    final guest = FakeSite('a', [])..failure = SourceStatus.authRequired;
    await expectLater(
      find(finder([guest]), dune),
      failsWith(SourceStatus.authRequired),
    );
    expect(await find(finder([guest, FakeSite('b', [])]), dune), isNull);
  });

  test('анонсоване не шукається', () async {
    final site = FakeSite('a', []);
    expect(await find(finder([site]), catalog('X', '2999-01-01')), isNull);
    expect(await find(finder([site]), catalog('Y', null)), isNull);
    expect(site.queries, isEmpty);
  });

  test('назва кирилицею йде до трекера, якщо оригінал не латиницею', () {
    expect(
      trackerQuery(catalog('Сім самураїв', '1954-04-26', original: '七人の侍')),
      'Сім самураїв',
    );
    expect(
      trackerQuery(catalog("Ocean's Eleven", '2001-12-07')),
      "Ocean's Eleven",
    );
  });

  test('актори фільму й серіалу мають різний формат ролей', () {
    final [first, second, third] = parseTmdbCast(
      jsonEncode({
        'aggregate_credits': {
          'cast': [
            {
              'id': 1,
              'name': 'A',
              'character': 'Paul',
              'profile_path': '/a.jpg',
            },
            {
              'id': 2,
              'name': 'B',
              'roles': [
                {'character': 'Chani'},
              ],
            },
            {'id': 3, 'name': 'C', 'character': '', 'profile_path': null},
            {'name': 'без номера'},
          ],
        },
      }),
    );
    expect((first.name, first.role), ('A', 'Paul'));
    expect('${first.photo}', 'https://image.tmdb.org/t/p/h632/a.jpg');
    expect(second.role, 'Chani');
    expect((third.role, third.photo), (null, null));
  });

  test('знімальна група: режисери перші, посади однієї людини разом', () {
    final film = parseTmdbCrew(
      jsonEncode({
        'credits': {
          'crew': [
            {'id': 1, 'name': 'A', 'job': 'Producer', 'profile_path': '/a.jpg'},
            {'id': 2, 'name': 'B', 'job': 'Original Music Composer'},
            {'id': 3, 'name': 'C', 'job': 'Stunts'},
            {'id': 1, 'name': 'A', 'job': 'Director'},
            {'id': 4, 'name': 'D', 'job': 'Novel'},
          ],
        },
      }),
    );
    expect(
      [for (final p in film) (p.name, p.role)],
      [('A', 'Режисер, продюсер'), ('D', 'Автор книги'), ('B', 'Композитор')],
    );
    expect('${film.first.photo}', 'https://image.tmdb.org/t/p/h632/a.jpg');
    expect(film.every((p) => p.crew), isTrue);
  });

  test('у серіалі лишаються режисери з найбільшою кількістю серій', () {
    final crew = parseTmdbCrew(
      jsonEncode({
        'created_by': [
          {'id': 9, 'name': 'Автор'},
        ],
        'aggregate_credits': {
          'crew': [
            for (var i = 1; i <= 8; i++)
              {
                'id': i,
                'name': '$i',
                'jobs': [
                  {'job': 'Director', 'episode_count': i},
                  {'job': 'Story Editor', 'episode_count': 50},
                ],
              },
          ],
        },
      }),
    );
    expect([for (final p in crew) p.name], ['8', '7', '6', '5', '4', 'Автор']);
    expect(crew.last.role, 'Автор серіалу');
  });

  test('роботи людини у групі: одна плитка на фільм з усіма посадами', () {
    Map<String, Object?> work(int id, String job, int votes) => {
      'id': id,
      'media_type': 'movie',
      'title': 'F$id',
      'vote_count': votes,
      'job': job,
    };
    final works = parseTmdbFilmography(
      jsonEncode({
        'cast': [work(5, '', 999)],
        'crew': [
          work(1, 'Writer', 10),
          work(1, 'Director', 10),
          work(2, 'Director', 500),
          work(3, 'Thanks', 900),
        ],
      }),
      crew: true,
    );
    expect(
      [for (final w in works) (w.title.title, w.role)],
      [('F2', 'Режисер'), ('F1', 'Режисер, сценарист')],
    );
  });

  test('фільмографія без повторів, ток-шоу й появ у ролі себе', () {
    Map<String, Object?> role(
      int id,
      String title,
      int votes, {
      String character = 'X',
      List<int> genres = const [],
    }) => {
      'id': id,
      'media_type': 'movie',
      'title': title,
      'release_date': '2020-01-01',
      'vote_count': votes,
      'character': character,
      'genre_ids': genres,
    };
    final roles = parseTmdbFilmography(
      jsonEncode({
        'cast': [
          role(1, 'Small', 5),
          role(2, 'Big', 900),
          role(2, 'Big', 900, character: 'Y'),
          role(3, 'Show', 999, genres: [10767]),
          role(4, 'Awards', 999, character: 'Self - Host'),
        ],
      }),
    );
    expect([for (final r in roles) r.title.title], ['Big', 'Small']);
  });

  test('роздача під іншою назвою приєднується за номером у TMDB', () {
    final jaguar = catalog('Ягуар', '1996-10-09', original: 'Le Jaguar');
    final groups = groupReleases([
      for (final title in [
        'Ягуар (1996) 1080p Ukr',
        'Jaguar 1996 720p',
        'Panther 1996 720p',
      ])
        describeRelease(
          id: title,
          source: 'a',
          title: title,
          sourceUrl: Uri.https('a.test'),
        ),
    ]);
    final (:titles, :others) = mergeMatches(
      matchCatalog([jaguar], groups),
      (group) => group.name == 'Jaguar' ? jaguar : null,
    );
    expect(titles.single.group?.releases, hasLength(2));
    expect(others.single.name, 'Panther');
  });

  test('роздачі розкладаються за фільмами каталогу, решта лишається', () {
    var id = 0;
    Release release(String title) => describeRelease(
      id: '${id++}',
      source: 'a',
      title: title,
      sourceUrl: Uri.https('a.test'),
    );
    final old = catalog('Дюна', '1984-12-14', original: 'Dune');
    final fresh = catalog('Дюна', '2021-09-15', original: 'Dune');
    final (:titles, :others) = matchCatalog(
      [fresh, old, dune],
      groupReleases([
        release('Дюна / Dune (1984) DVDRip Ukr'),
        release('Дюна / Dune (2021) BDRip 1080p Ukr'),
        // Той самий фільм з іншим роком не зникає.
        release('Дюна / Dune (2020) BDRip 720p Ukr'),
        release('Френк Герберт - Дюна (2021) [FB2]'),
      ]),
    );
    expect([for (final m in titles) m.group?.year], [2021, 1984, null]);
    expect(
      [for (final group in others) group.releases.single.title],
      [contains('(2020)'), contains('FB2')],
    );
  });

  test('причина: прем’єра попереду, прокат чи просто немає', () {
    final now = DateTime(2026, 12, 25);
    ReleaseDates dates(Map<String, List<(int, String)>> byCountry) =>
        parseReleaseDates(
          jsonEncode({
            'results': [
              for (final MapEntry(:key, :value) in byCountry.entries)
                {
                  'iso_3166_1': key,
                  'release_dates': [
                    for (final (type, date) in value)
                      {'type': type, 'release_date': '${date}T00:00:00.000Z'},
                  ],
                },
            ],
          }),
        );
    MissingReason reason(String? released, ReleaseDates? known) =>
        MissingReason.of(catalog('X', released), known, now);

    final running = dates({
      'US': [(1, '2026-12-02'), (3, '2026-12-18')],
      'UA': [(3, '2026-12-17'), (3, '2027-06-01')],
    });
    expect(running.cinema, DateTime.utc(2026, 12, 17));
    expect(running.digital, isNull);
    expect(reason('2026-12-15', running), MissingReason.cinema);
    // Уже є онлайн або в кіно не показували.
    expect(
      reason(
        '2026-12-01',
        dates({
          'US': [(3, '2026-12-01'), (4, '2026-12-20')],
        }),
      ),
      MissingReason.none,
    );
    expect(reason('2026-12-15', dates({})), MissingReason.none);
    expect(reason('2026-12-15', null), MissingReason.none);
    expect(reason('2027-05-01', null), MissingReason.upcoming);
    expect(reason(null, null), MissingReason.none);
  });

  test('архів старого кіно не замінює входу в трекер', () async {
    final tracker = FakeSite('a', [])..failure = SourceStatus.authRequired;
    final old = OldFilms(['The General (1926) DVDRip']);
    final both = finder([tracker, old]);
    // Нового фільму там бути не може, тож і питати нема чого.
    await expectLater(
      find(both, catalog('Dune', '2021-01-01')),
      failsWith(SourceStatus.authRequired),
    );
    expect(old.queries, isEmpty);
    // «Немає» від архіву не означає, що фільму немає на трекері.
    await expectLater(
      find(both, catalog('Wings', '1927-01-01')),
      failsWith(SourceStatus.authRequired),
    );
    expect(await find(both, catalog('The General', '1926-01-01')), isNotNull);
  });
}
