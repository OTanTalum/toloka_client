import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/artwork_finder.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/request_queue.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/storage/database.dart';
import 'package:toloka_client/storage/library_store.dart';

import 'fake_http.dart';

TitleGroup titled(String title) => groupReleases([
  describeRelease(
    id: '1',
    source: 'demo',
    title: title,
    sourceUrl: Uri.https('a.test'),
  ),
]).single;

Map<String, Object?> film(String title, String date, {String? path}) => {
  'id': 1,
  'media_type': 'movie',
  'title': title,
  'original_title': title,
  'release_date': date,
  'poster_path': path ?? '/p.jpg',
  'backdrop_path': '/b.jpg',
};

String results(List<Map<String, Object?>> items) =>
    jsonEncode({'results': items});

class FakePages extends DemoSource implements ArtworkSource {
  FakePages(this.answer);

  Artwork Function() answer;
  int calls = 0;

  @override
  Future<Artwork> findArtwork(
    Release release, {
    required CancelSignal cancel,
  }) async {
    calls++;
    return answer();
  }
}

void main() {
  group('TMDB', () {
    test('бере збіг за назвою, роком і типом', () async {
      final (dio, seen) = fakeDio(
        (_) => reply(
          results([
            film('Dune', '1984-12-14', path: '/old.jpg'),
            {
              'id': 2,
              'media_type': 'tv',
              'name': 'Dune',
              'first_air_date': '2021-01-01',
              'poster_path': '/tv.jpg',
            },
            {'id': 3, 'media_type': 'person', 'name': 'Dune'},
            film('Dune', '2021-09-15', path: '/new.jpg'),
          ]),
        ),
      );
      final tmdb = Tmdb(dio, 'short', gap: Duration.zero);
      final found = await tmdb.findArtwork(
        titled('Дюна / Dune (2021) 1080p'),
        cancel: CancelSignal(),
      );
      expect('${found.poster}', 'https://image.tmdb.org/t/p/w500/new.jpg');
      expect('${found.wide}', 'https://image.tmdb.org/t/p/w1280/b.jpg');
      final request = seen.single;
      expect(request.uri.path, '/3/search/multi');
      expect(request.uri.queryParameters, {
        'query': 'Dune',
        'language': 'uk-UA',
        'api_key': 'short',
      });
    });

    test('довгий ключ іде заголовком, чужий фільм не підходить', () async {
      final (dio, seen) = fakeDio(
        (_) => reply(
          results([film('Other', '2001-01-01'), film('Else', '2026-01-01')]),
        ),
      );
      final tmdb = Tmdb(dio, 'k' * 200, gap: Duration.zero);
      expect(
        await tmdb.findArtwork(
          titled('Dune (2021) 1080p'),
          cancel: CancelSignal(),
        ),
        noArtwork,
      );
      expect(seen.single.headers['Authorization'], 'Bearer ${'k' * 200}');
      expect(seen.single.uri.queryParameters.containsKey('api_key'), isFalse);
    });

    test('серіал може мати рік сезону, а не першого показу', () {
      final found = parseTmdbSearch(
        results([
          {
            'id': 2,
            'media_type': 'tv',
            'name': 'The Institute',
            'first_air_date': '2023-07-13',
            'poster_path': '/i.jpg',
          },
        ]),
      );
      TmdbTitle? pick(TitleKind kind) => pickTmdbTitle(
        found,
        names: ['The Institute'],
        year: 2026,
        kind: kind,
      );
      expect(pick(TitleKind.series), isNotNull);
      expect(pick(TitleKind.film), isNull);
    });

    test('без українського опису береться англійський', () async {
      Future<(TmdbDetails?, List<Seen>)> details({
        required String ukrainian,
        int englishStatus = 200,
      }) async {
        final (dio, seen) = fakeDio((request) {
          if (request.uri.path.endsWith('multi')) {
            return reply(results([film('Dune', '2021-09-15')]));
          }
          final english = request.uri.queryParameters['language'] == 'en-US';
          return reply(
            jsonEncode({
              'overview': english ? 'A desert planet.' : ukrainian,
              'genres': [
                {'id': 878, 'name': english ? 'Sci-Fi' : 'Фантастика'},
                {'id': 1, 'name': null},
              ],
              'credits': {
                'cast': [
                  {'id': 7, 'name': 'Zendaya'},
                ],
              },
            }),
            status: english ? englishStatus : 200,
          );
        });
        final tmdb = Tmdb(dio, 'k', gap: Duration.zero);
        final group = titled('Dune (2021) 1080p');
        final cancel = CancelSignal();
        final found = await tmdb.findDetails(group, cancel: cancel);
        // Актори вже є у відповіді з описом.
        final before = seen.length;
        expect(await tmdb.findCast(group, cancel: cancel), hasLength(1));
        expect(seen, hasLength(before));
        return (found, seen);
      }

      final (translated, two) = await details(ukrainian: 'Пустельна планета.');
      expect(translated!.genres, [(id: 878, name: 'Фантастика')]);
      expect(translated.overview, 'Пустельна планета.');
      expect(translated.translated, isTrue);
      expect(two, hasLength(2));

      final (fallback, three) = await details(ukrainian: ' ');
      expect(fallback!.genres.single.name, 'Фантастика');
      expect(fallback.overview, 'A desert planet.');
      expect(fallback.translated, isFalse);
      expect(three, hasLength(3));

      final (failed, _) = await details(ukrainian: '', englishStatus: 500);
      expect(failed!.genres.single.name, 'Фантастика');
      expect(failed.overview, isNull);
    });

    test(
      'рекомендації — з тієї самої відповіді, без постера не беруться',
      () async {
        final (dio, seen) = fakeDio(
          (request) => reply(
            request.uri.path.endsWith('multi')
                ? results([film('Dune', '2021-09-15')])
                : jsonEncode({
                    'recommendations': {
                      'results': [
                        {
                          'id': 4,
                          'media_type': 'movie',
                          'title': 'Arrival',
                          'poster_path': '/a.jpg',
                        },
                        {'id': 5, 'media_type': 'movie', 'title': 'Unknown'},
                      ],
                    },
                  }),
          ),
        );
        final tmdb = Tmdb(dio, 'k', gap: Duration.zero);
        final group = titled('Dune (2021) 1080p');
        final cancel = CancelSignal();
        final found = await tmdb.findRecommendations(group, cancel: cancel);
        expect(found.single.title, 'Arrival');
        await tmdb.findRecommendations(group, cancel: cancel);
        expect(seen, hasLength(2));
      },
    );

    test('незрозуміла відповідь — помилка джерела', () {
      for (final body in ['<html>', '{}', '[]']) {
        for (final parse in [
          parseTmdbSearch,
          parseTmdbCast,
          parseTmdbCrew,
          parseTmdbDetails,
        ]) {
          expect(() => parse(body), throwsA(isA<SourceException>()));
        }
      }
    });

    test('після 429 і з хибним ключем запити зупиняються', () async {
      for (final status in [429, 401]) {
        final (dio, seen) = fakeDio((_) => reply('', status: status));
        final tmdb = Tmdb(dio, 'k', gap: Duration.zero);
        for (final name in ['A (2020)', 'B (2020)', 'C (2020)']) {
          await expectLater(
            tmdb.findArtwork(titled(name), cancel: CancelSignal()),
            throwsA(isA<SourceException>()),
          );
        }
        expect(seen, hasLength(1));
      }
    });
  });

  test('терміновий запит іде першим, повторний не потрібен', () async {
    final order = <String>[];
    final queue = RequestQueue<String>((id, _) async {
      order.add(id);
      return id;
    }, gap: Duration.zero);
    final cancel = CancelSignal();
    await Future.wait([
      queue.get('1', cancel),
      queue.get('2', cancel),
      queue.get('3', cancel, urgent: true),
      queue.get('2', cancel),
    ]);
    expect(order, ['1', '3', '2']);
  });

  test('черга забуває найдавніші й застарілі відповіді', () async {
    var now = DateTime(2026);
    final loads = <String>[];
    final queue = RequestQueue<String>(
      (id, _) async {
        loads.add(id);
        return id;
      },
      gap: Duration.zero,
      limit: 2,
      maxAge: const Duration(hours: 1),
      now: () => now,
    );
    final cancel = CancelSignal();
    for (final id in ['1', '2', '3', '2', '1']) {
      await queue.get(id, cancel);
    }
    expect(loads, ['1', '2', '3', '1']);
    now = now.add(const Duration(hours: 1));
    await queue.get('1', cancel);
    expect(loads, ['1', '2', '3', '1', '1']);
  });

  group('пошук зображень', () {
    late AppDatabase db;
    late LibraryStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LibraryStore(db);
    });
    tearDown(() => db.close());

    final dune = titled('Dune (2021) 1080p');
    final poster = Uri.https('a.test', '/p.jpg');
    Future<Artwork> find(FakePages pages, [Tmdb? tmdb]) => ArtworkFinder(
      store,
      {'demo': pages},
      tmdb,
    ).find(dune, cancel: CancelSignal());

    test('і знайдене, і відсутнє запам’ятовується', () async {
      final empty = FakePages(() => noArtwork);
      expect(await find(empty), noArtwork);
      expect(await find(empty), noArtwork);
      expect(empty.calls, 1);
      // Невдалий пошук повторюється за кілька днів.
      await db.customStatement(
        "UPDATE artworks SET checked_at = strftime('%s','now') - 4 * 86400",
      );
      final pages = FakePages(() => (poster: poster, wide: poster));
      expect((await find(pages)).poster, poster);
      expect((await find(pages)).poster, poster);
      expect(pages.calls, 1);
    });

    test('збій не запам’ятовується', () async {
      final pages = FakePages(
        () => throw const SourceException(SourceStatus.rateLimited),
      );
      await expectLater(find(pages), throwsA(isA<SourceException>()));
      pages.answer = () => (poster: poster, wide: null);
      expect((await find(pages)).poster, poster);
    });

    test('TMDB питають першим, сторінку — лише без нього', () async {
      final pages = FakePages(() => (poster: poster, wide: null));
      expect((await find(pages)).poster, poster);
      final (dio, _) = fakeDio(
        (_) => reply(results([film('Dune', '2021-09-15')])),
      );
      // Неповний результат збірки без ключа шукається ще раз.
      final found = await find(pages, Tmdb(dio, 'k', gap: Duration.zero));
      expect(found.poster!.host, 'image.tmdb.org');
      expect(pages.calls, 1);
    });
  });

  test('база першої версії оновлюється без втрати обраного', () async {
    final old = NativeDatabase.memory(
      setup: (raw) {
        raw
          ..execute(
            'CREATE TABLE favorites ("key" TEXT NOT NULL PRIMARY KEY, '
            'data TEXT NOT NULL, added_at INTEGER NOT NULL)',
          )
          ..execute(
            'CREATE TABLE posters (source TEXT NOT NULL, release_id TEXT '
            'NOT NULL, url TEXT NOT NULL, PRIMARY KEY (source, release_id))',
          )
          ..execute(
            "INSERT INTO favorites VALUES ('x', '[{\"id\":\"1\",\"source\":"
            '"demo","title":"Dune (2021)","sourceUrl":"https://a.test"}]\', 1)',
          )
          ..execute('PRAGMA user_version = 1');
      },
    );
    final db = AppDatabase(old);
    addTearDown(db.close);
    final store = LibraryStore(db);
    expect((await store.favorites()).single.name, 'Dune');
    expect(await store.artwork(titled('Dune (2021)'), tmdb: false), isNull);
  });
}
