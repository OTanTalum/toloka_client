import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/detail_search.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/title_metadata.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/source_adapters/uakino_source.dart';
import 'package:toloka_client/source_adapters/video_index_source.dart';
import 'package:toloka_client/source_adapters/yts_source.dart';

import '../sources/fake_http.dart';

void main() {
  final title = parseTmdbSearch(jsonEncode({
    'results': [
      {'id': 8, 'media_type': 'movie', 'title': 'Межі кохання',
        'original_title': 'Hranice lásky', 'release_date': '2022-01-01'},
    ],
  })).single;
  final info = TitleMetadata.parse(title, {
    'vote_average': 6.5, 'vote_count': 45,
    'external_ids': {'imdb_id': 'tt1234567'},
    'translations': {'translations': [
      {'iso_639_1': 'en', 'data': {'title': 'Borders of Love'}},
    ]},
    'alternative_titles': {'titles': [
      {'iso_3166_1': 'US', 'title': 'Borders of Love'},
    ]},
  });

  test('TMDB names are unique and ratings never cross IDs or sources', () {
    expect(info.names, ['Hranice lásky', 'Межі кохання', 'Borders of Love']);
    expect(info.tmdb?.value, 6.5);
    const body = '{"meta":{"imdb_id":"tt1234567","imdbRating":"7.8"}}';
    expect(parseImdb(body, info.imdb!)?.value, 7.8);
    expect(parseImdb(body, 'tt0000001'), isNull);
    expect(parseImdb('{"meta":{"id":"tt1234567"}}', info.imdb!), isNull);
  });

  test('TPB omits category whitelist, flags are opt-in, music videos survive', () async {
    final (dio, seen) = fakeDio((_) => reply('{"hits":[]}'));
    for (final enabled in [false, true]) {
      await VideoIndexSource(dio, VideoIndex.pirateBay,
          adultVideo: enabled, noSeeds: enabled).search(
        SearchQuery(title: 'Sintel'), cancel: CancelSignal(),
      );
      final q = seen.last.uri.queryParameters;
      expect(q.containsKey('c'), isFalse);
      expect(q['t'], 'thepiratebay');
      expect(q.containsKey('xxx'), enabled);
      expect(q.containsKey('dead'), enabled);
    }
    for (final c in ['Video / Music Videos', 'TV / HD', 'Movies / DVD',
        'Anime / Raw', 'Video / Other', 'Sports', 'Documentaries']) {
      expect(videoCategory(c, 'Example', broad: true), isTrue, reason: c);
    }
    expect(videoCategory('Other', 'Example.mkv', broad: true), isTrue);
    expect(videoCategory('Audio / Music', 'Example.flac', broad: true), isFalse);
    expect(videoCategory('Anime / Literature / raw', 'Book', broad: true), isFalse);
  });

  test('Nyaa four-digit episodes match the series without uploader prefixes', () {
    final page = parseKnaben(jsonEncode({'hits': [
      for (final prefix in ['[ToonsHub] One Piece EP1171', '[SubsPlease] One Piece - 1171'])
        {'hash': prefix.length.toString().padLeft(40, '0'), 'trackerId': 'nyaasi',
         'category': 'Anime / Subbed', 'title': '$prefix (1080p) [ABCDEF12].mkv'},
    ]}), VideoIndex.nyaa);
    expect(page.releases, hasLength(2));
    for (final item in page.releases) {
      expect(item.kind, TitleKind.series);
      expect(parseNames(item.title).first, 'One Piece');
    }
  });

  test('one failure does not hide later translations or ID matches', () async {
    final (dio, seen) = fakeDio((r) {
      final q = r.uri.queryParameters;
      if (r.uri.host == 'uakino.best') return reply('blocked', status: 403);
      if (r.uri.host == 'movies-api.accel.li') {
        return reply(jsonEncode({'status': 'ok', 'data': {'movie_count': 1, 'movies': [
          {'title': 'Different title', 'slug': 'example', 'year': 2022,
            'imdb_code': info.imdb, 'torrents': [{'hash': 'a' * 40, 'quality': '720p'}]},
        ]}}));
      }
      return reply(jsonEncode({'hits': [
        if (q['q'] == 'Borders of Love')
          {'title': 'Borders.of.Love.2022.1080p', 'hash': 'b' * 40,
           'trackerId': '1337x', 'category': 'Movies / HD'},
        {'title': 'Borders.of.Love.1980.1080p', 'hash': 'c' * 40,
         'trackerId': '1337x', 'category': 'Movies / HD'},
      ]}));
    });
    final updates = await detailSearch(
      target: TitleGroup.unreleased(names: [title.title], year: title.year, kind: title.kind),
      sources: [UaKinoSource(dio), YtsSource(dio), VideoIndexSource(dio, VideoIndex.one337),
        VideoIndexSource(dio, VideoIndex.eztv)],
      metadata: info, cancel: CancelSignal(), gap: Duration.zero,
    ).toList();
    expect(updates.first.group, isNull);
    expect(updates.last.group!.releases, hasLength(2));
    expect(updates.last.reports, hasLength(3));
    expect(updates.last.reports.first.status, SourceStatus.blocked);
    expect(seen.any((r) => r.uri.queryParameters['query_term'] == info.imdb), isTrue);
  });
}
