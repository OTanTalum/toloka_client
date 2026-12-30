import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/source_adapters/yts_source.dart';
import 'package:toloka_client/storage/release_json.dart';

void main() {
  test('YTS keeps all encodes and restores magnets after caching', () async {
    final page = parseYts(jsonEncode({
      'status': 'ok',
      'data': {
        'movie_count': 2, 'limit': 1,
        'movies': [
          {
            'title': 'Sex-Positive', 'year': 2024,
            'slug': 'sex-positive-2024', 'language': 'en',
            'torrents': [
              for (var i = 1; i <= 5; i++)
                {
                  'hash': i.toString().padLeft(40, '0'),
                  'quality': i <= 2 ? '720p' : '1080p',
                  'seeds': i, 'size_bytes': 1200000000,
                  'video_codec': i == 5 ? 'x265' : 'x264',
                },
              {'hash': 'bad'},
            ],
          },
        ],
      },
    }));
    expect(page.nextCursor, '2');
    expect(groupReleases(page.releases).single.releases, hasLength(5));
    expect(page.releases.where((r) => r.quality == Quality.fullHd1080), hasLength(3));
    final file = releaseFromJson(releaseToJson(page.releases.last));
    expect(file.ukrainian, isNull);
    expect(file.seeders, 5);
    final torrent = await YtsSource(Dio()).loadTorrent(file, cancel: CancelSignal());
    expect(torrent.magnet.queryParameters['xt'], 'urn:btih:${file.id}');
  });

  test('YTS distinguishes a missing film from a failed request', () {
    expect(parseYts('{"status":"ok","data":{"movie_count":0}}').releases, isEmpty);
    expect(() => parseYts('<html>'), throwsA(isA<SourceException>()));
    expect(() => parseYts('{"status":"error"}'), throwsA(isA<SourceException>()));
  });
}
