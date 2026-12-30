import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/source_adapters/archive_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/torrent/torrent_data.dart';

import '../sources/fake_http.dart';

Map<String, Object?> item(String id, Object title, Object? year) => {
  'identifier': id,
  'title': title,
  'year': ?year,
  'publicdate': '2005-04-15T15:14:13Z',
};

String answer(List<Map<String, Object?>> docs, {int? total}) => jsonEncode({
  'response': {'numFound': total ?? docs.length, 'start': 0, 'docs': docs},
});

void main() {
  final now = DateTime(2026, 12, 29);

  test(
    'просить лише вільне за віком і з позначкою суспільного надбання',
    () async {
      final (dio, seen) = fakeDio(
        (_) => reply(answer([item('TheGeneral', 'The General', '1927')])),
      );
      final page = await ArchiveSource(dio, now: () => now).search(
        SearchQuery(title: 'The General NOT 1927'),
        cancel: CancelSignal(),
      );

      final uri = seen.single.uri;
      expect(uri.host, 'archive.org');
      expect(uri.queryParametersAll['fl[]'], contains('identifier'));
      final query = uri.queryParameters['q']!;
      expect(query, contains('year:[1880 TO 1930]'));
      expect(query, contains('licenseurl:*publicdomain*'));
      expect(query, endsWith('title:(the AND general AND not)'));

      final release = page.releases.single;
      expect(release.title, 'The General (1927)');
      expect(release.year, 1927);
      expect(release.kind, TitleKind.film);
      expect('${release.sourceUrl}', 'https://archive.org/details/TheGeneral');
      expect(release.addedOn, DateTime.utc(2005, 4, 15));
      expect(isVideo(release), isTrue);
      expect(page.nextCursor, isNull);
    },
  );

  test('новіший фільм не проходить, навіть якщо сайт його віддав', () {
    final page = parseArchiveSearch(
      answer([
        item('a', 'Cleopatra (1963)', '1963'),
        item('b', 'Без року', null),
        item('../c', 'Чужа адреса', '1920'),
        item('d', ['Nosferatu', 'x'], ['1922']),
      ], total: 120),
      page: 2,
      pageSize: 50,
      lastYear: 1930,
    );
    expect(page.releases.map((r) => r.title), ['Nosferatu (1922)']);
    expect(page.nextCursor, '3');
    expect(
      () => parseArchiveSearch('<html>', page: 1, pageSize: 50, lastYear: 1930),
      throwsA(isA<SourceException>()),
    );
  });

  test('назви архіву стають такими, як у каталозі', () {
    List<String> names(String raw) => parseNames(archiveTitle(raw, 1925));
    expect(names('Charlie Chaplin\'s "The Rink"'), ['The Rink']);
    expect(names('Bronenosets Potyomkin (Battleship Potemkin)'), [
      'Bronenosets Potyomkin',
      'Battleship Potemkin',
    ]);
    expect(names('The General (complete & clearer) (1926)'), ['The General']);
    expect(names('Steamboat_Bill'), ['Steamboat Bill']);
    expect(names('Wings Directed By William Wellman'), ['Wings']);
  });

  test('без слів сайт не питає', () async {
    final (dio, seen) = fakeDio((_) => reply(''));
    final page = await ArchiveSource(dio)
        .search(SearchQuery(title: '!?'), cancel: CancelSignal());
    expect(page.releases, isEmpty);
    expect(seen, isEmpty);
  });

  test('торент бере із сервера архіву, але не з чужого сайту', () async {
    final release = parseArchiveSearch(
      answer([item('TheGeneral', 'The General', '1927')]),
      page: 1,
      pageSize: 50,
      lastYear: 1930,
    ).releases.single;
    Future<TorrentData> load(String target) {
      final (dio, _) = fakeDio(
        (request) => request.uri.host == 'archive.org'
            ? reply(
                '',
                status: 302,
                headers: {
                  'location': [target],
                },
              )
            : reply(sampleTorrent()),
      );
      return ArchiveSource(dio).loadTorrent(release, cancel: CancelSignal());
    }

    expect(
      await load('https://dn1.ca.archive.org/0/items/x.torrent'),
      isA<TorrentFileData>(),
    );
    for (final other in [
      'https://archive.org.evil.test/x.torrent',
      'http://dn1.ca.archive.org/x.torrent',
    ]) {
      await expectLater(load(other), throwsA(isA<SourceException>()));
    }
  });

  test('роздачі архіву й трекера збираються в один фільм', () {
    final archive = parseArchiveSearch(
      answer([item('TheGeneral', 'The General', '1926')]),
      page: 1,
      pageSize: 50,
      lastYear: 1930,
    ).releases.single;
    final tracker = describeRelease(
      id: '1',
      source: 'toloka',
      title: 'Генерал / The General (1926) BDRip 1080p',
      sourceUrl: Uri.https('a.test'),
    );
    expect(groupReleases([archive, tracker]).single.releases, hasLength(2));
  });
}
