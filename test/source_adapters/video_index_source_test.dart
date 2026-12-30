import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/source_adapters/video_index_source.dart';
import 'package:toloka_client/storage/release_json.dart';

void main() {
  const hash = 'abcdef0123456789abcdef0123456789abcdef01';
  const film = {
    'title': 'Sintel.2010.1080p.WEB.H264',
    'hash': hash,
    'trackerId': 'thepiratebay',
    'category': 'Movies / HD',
    'liveSeeders': 102,
    'seeders': 57,
    'bytes': 583689809,
    'details': 'https://untrusted.example/item',
  };

  test('Knaben paginates raw hits but keeps only selected videos', () async {
    final page = parseKnaben(jsonEncode({
      'hits': [
        film,
        {...film, 'hash': hash.toUpperCase()},
        {...film, 'trackerId': '1337x', 'hash': '1' * 40},
        {...film, 'category': 'PC / Software', 'hash': '2' * 40},
        {...film, 'hash': 'invalid'},
      ],
      'total': {'value': 9},
    }), VideoIndex.pirateBay, offset: 2);
    expect(page.nextCursor, '7');
    final file = releaseFromJson(releaseToJson(page.releases.single));
    expect(file.source, 'index_thepiratebay');
    expect(file.sourceUrl.host, 'knaben.org');
    expect(file.quality, Quality.fullHd1080);
    expect(file.year, 2010);
    expect(file.seeders, 102);
    final source = VideoIndexSource(Dio(), VideoIndex.pirateBay);
    final data = await source.loadTorrent(file, cancel: CancelSignal());
    expect(data.magnet.queryParameters['xt'], 'urn:btih:$hash');
  });

  test('Nyaa and 1337x use independent tracker filters', () {
    for (final index in [VideoIndex.nyaa, VideoIndex.one337]) {
      final body = jsonEncode({
        'hits': [
          {...film, 'trackerId': index.key, 'category': 'Anime / English'},
        ],
      });
      expect(parseKnaben(body, index).releases.single.source, 'index_${index.key}');
      expect(parseKnaben(body, VideoIndex.pirateBay).releases, isEmpty);
    }
  });

  test('EZTV retains the show ID across pages and rejects unrelated episodes', () {
    const episode = {
      'title': 'The Sinner S04E08 1080p HEVC x265-MeGusta EZTV',
      'id': 42, 'imdb_id': '6048596', 'hash': hash, 'seeds': 0,
      'size_bytes': '1234',
    };
    final body = jsonEncode({
      'torrents_count': 129,
      'torrents': [episode, {...episode, 'imdb_id': '9999999', 'hash': '3' * 40}],
    });
    final page = parseEpisodes(body, 'tt6048596');
    expect(page.nextCursor, 'tt6048596:2');
    final release = page.releases.single;
    expect(release.seasons?.first, 4);
    expect(release.kind, TitleKind.series);
    expect(release.seeders, 0);
    expect(release.sizeBytes, 1234);
    expect(parseEpisodes(body, 'tt6048596', page: 2).nextCursor, isNull);
    expect(VideoIndexSource(Dio(), VideoIndex.eztv)
        .mayHave(kind: TitleKind.film, year: 2024), isFalse);
  });

  test('Empty catalog and malformed response are different states', () {
    expect(parseEpisodes('{"torrents_count":0}', 'tt6048596').releases, isEmpty);
    expect(() => parseEpisodes('[]', 'tt6048596'), throwsA(isA<SourceException>()));
    expect(() => parseKnaben('<html>', VideoIndex.nyaa), throwsA(isA<SourceException>()));
  });
}
