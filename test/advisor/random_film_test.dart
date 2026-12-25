import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/advisor/random_film.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/availability.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/storage/database.dart';
import 'package:toloka_client/storage/library_store.dart';

import '../ui/fake_tmdb.dart';

/// Сайт, де кожну назву роздає вказана кількість людей.
class SeededSite extends DemoSource {
  SeededSite(this.id, this.seeders);

  @override
  final String id;
  final Map<String, int> seeders;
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
    return SourcePage(releases);
  }

  List<Release> get releases => [
    for (final MapEntry(key: title, value: count) in seeders.entries)
      describeRelease(
        id: title,
        source: id,
        title: title,
        seeders: count,
        sourceUrl: Uri.https('a.test'),
      ),
  ];
}

const dune = 'Дюна / Dune (2021) 1080p';
const dune2 = 'Дюна: Частина друга / Dune: Part Two (2024) 1080p';
const wonka = 'Вонка / Wonka (2023) 1080p';
const chernobyl = 'Чорнобиль (Сезон 1) / Chernobyl (2019) 1080p';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  RandomPicker picker(List<ReleaseSource> sites, {Tmdb? tmdb, int seed = 1}) =>
      RandomPicker(
        tmdb,
        AvailabilityFinder(LibraryStore(db), sites, gap: Duration.zero),
        random: Random(seed),
      );
  Future<String?> pick(
    RandomPicker picker, {
    TitleKind? kind,
    Mood? mood,
    List<Release> latest = const [],
  }) async => (await picker.pick(
    kind: kind,
    mood: mood,
    latest: groupReleases(latest),
    cancel: CancelSignal(),
  ))?.group.name;

  test('рівно 10 підходить, 9 — ні', () async {
    for (var seed = 0; seed < 8; seed++) {
      final site = SeededSite('a', {dune: 9, wonka: 9, dune2: 10});
      final name = await pick(picker([site], tmdb: fakeTmdb(), seed: seed));
      expect(name, anyOf(isNull, 'Дюна: Частина друга'));
    }
  });

  test('досить одного трекера з десятьма', () async {
    final a = SeededSite('a', {dune: 2, wonka: 2, dune2: 2});
    final b = SeededSite('b', {dune: 30, wonka: 30, dune2: 30});
    final found = await picker([
      a,
      b,
    ], tmdb: fakeTmdb()).pick(cancel: CancelSignal());
    expect(found!.group.seeders, 30);
  });

  test('не повторюється, доки є інше', () async {
    final site = SeededSite('a', {dune: 20, wonka: 20, dune2: 20});
    // Обидва фільми на одній сторінці каталогу.
    final random = picker([site], tmdb: fakeTmdb(), seed: 0);
    final names = [for (var i = 0; i < 2; i++) await pick(random)];
    expect(names.nonNulls.toSet(), hasLength(names.nonNulls.length));
  });

  test('без входу питає лише один раз і пояснює', () async {
    final site = SeededSite('a', {})..failure = SourceStatus.authRequired;
    await expectLater(
      pick(picker([site], tmdb: fakeTmdb())),
      throwsA(
        isA<SourceException>().having(
          (e) => e.status,
          'status',
          SourceStatus.authRequired,
        ),
      ),
    );
    expect(site.queries, hasLength(1));
  });

  test('сайт без входу не заважає іншому', () async {
    final locked = SeededSite('a', {})..failure = SourceStatus.authRequired;
    final open = SeededSite('b', {dune: 20, wonka: 20, dune2: 20});
    expect(await pick(picker([locked, open], tmdb: fakeTmdb())), isNotNull);
  });

  test('на трекерах порожньо: вибір із новинок за типом і роздачею', () async {
    final latest = SeededSite('a', {dune: 3, wonka: 40, chernobyl: 40});
    final random = picker([SeededSite('a', {})], tmdb: fakeTmdb());
    expect(
      await pick(random, kind: TitleKind.film, latest: latest.releases),
      'Вонка',
    );
    expect(
      await pick(random, kind: TitleKind.series, latest: latest.releases),
      'Чорнобиль',
    );
  });

  test('без каталогу вибирає з новинок', () async {
    final latest = SeededSite('a', {dune: 3, wonka: 40}).releases;
    expect(await pick(picker([]), latest: latest), 'Вонка');
  });

  test('настрій діє й на новинки', () async {
    final latest = SeededSite('a', {dune: 40}).releases;
    final sites = [SeededSite('a', {})];
    expect(
      await pick(
        picker(sites, tmdb: fakeTmdb()),
        mood: Mood.laugh,
        latest: latest,
      ),
      isNull,
    );
    expect(
      await pick(
        picker(sites, tmdb: fakeTmdb()),
        mood: Mood.otherWorld,
        latest: latest,
      ),
      'Дюна',
    );
  });

  test('настрій стає умовою каталогу, окремою для серіалів', () async {
    final seen = <Uri>[];
    await pick(
      picker([SeededSite('a', {})], tmdb: fakeTmdb(seen: seen)),
      mood: Mood.fright,
    );
    Map<String, String> query(String type) =>
        seen.firstWhere((u) => u.path == '/3/discover/$type').queryParameters;
    expect(query('movie'), containsPair('with_genres', '27'));
    expect(query('tv'), containsPair('with_keywords', '315058'));
    expect(query('tv'), isNot(contains('with_genres')));
  });

  test('за один раз перевіряє не більше шести назв', () async {
    final site = SeededSite('a', {});
    await pick(picker([site], tmdb: fakeTmdb()));
    expect(site.queries.length, lessThanOrEqualTo(RandomPicker.attempts));
  });
}
