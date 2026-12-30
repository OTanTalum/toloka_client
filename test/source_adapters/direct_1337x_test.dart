import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/source_adapters/video_index_source.dart';
import 'package:toloka_client/storage/release_json.dart';

import '../sources/fake_http.dart';

void main() {
  const hash = '0123456789abcdef0123456789abcdef01234567';
  final query = SearchQuery(title: 'Test Movie');
  const list = '''
    <table><tbody>
      <tr><td class="coll-1 name"><a href="/sub/42/HD/">HD</a>
        <a href="/torrent/123/Test-Movie/">Test.Movie.2022.1080p</a></td>
        <td class="coll-2 seeds">1,234</td>
        <td class="coll-4 size">1.5 GB<span>uploader</span></td></tr>
      <tr><td><a href="/sub/15/apps/">Software</a>
        <a href="/torrent/789/App/">App</a></td></tr>
    </tbody></table><a href="/search/Test%20Movie/2/">2</a>
  ''';

  test('direct results, paging and loading only the chosen cached release', () async {
    final (dio, seen) = fakeDio((r) {
      if (r.uri.path.startsWith('/torrent/')) {
        return reply('<ul><li><a href="magnet:?xt=urn:btih:$hash&amp;tr=bad">go</a></li></ul>');
      }
      if (r.uri.path.endsWith('/2/')) return reply('No results found');
      return reply(list);
    });
    final source = VideoIndexSource(dio, VideoIndex.one337);
    final page = await source.search(query, cancel: CancelSignal());
    expect(seen.single.uri.toString(), 'https://1337x.to/search/Test%20Movie/1/');
    final r = releaseFromJson(releaseToJson(page.releases.single));
    expect(r.id, 'page:123');
    expect(r.sizeBytes, 1500000000);
    expect(r.quality, Quality.fullHd1080);
    expect(r.seeders, 1234);
    expect(page.nextCursor, 'page:2');
    expect((await source.search(query, cursor: page.nextCursor, cancel: CancelSignal())).releases, isEmpty);
    expect(seen.last.uri.path, endsWith('/2/'));
    final file = await source.loadTorrent(r, cancel: CancelSignal());
    expect(file.magnet.queryParameters['xt'], 'urn:btih:$hash');
    expect(file.magnet.toString(), isNot(contains('bad')));
    expect(seen.last.uri.path, '/torrent/123/Test-Movie/');
    expect(seen.every((r) => r.uri.host == '1337x.to'), isTrue);
  });

  test('cached links must match the original host and numeric ID', () async {
    final (dio, seen) = fakeDio((_) => reply(list));
    final source = VideoIndexSource(dio, VideoIndex.one337);
    final result = await source.search(query, cancel: CancelSignal());
    for (final url in ['https://example.org/torrent/123/slug/', 'https://1337x.to/torrent/456/slug/']) {
      final item = Release(id: 'page:123', title: result.releases.single.title,
          source: source.id, sourceUrl: Uri.parse(url));
      await expectLater(source.loadTorrent(item, cancel: CancelSignal()),
          throwsA(isA<SourceException>()));
    }
    expect(seen, hasLength(1));
  });

  test('Knaben fallback keeps its cursor and cached hashes', () async {
    final (dio, seen) = fakeDio((r) {
      if (r.uri.host == '1337x.to') return reply('Forbidden', status: 403);
      return reply(jsonEncode({'hits': [
        {'title': 'Test Movie 2022 720p', 'trackerId': '1337x',
         'category': 'Movies / HD', 'hash': hash},
      ], 'total': {'value': 2}}));
    });
    final source = VideoIndexSource(dio, VideoIndex.one337);
    final page = await source.search(query, cancel: CancelSignal());
    expect(page.nextCursor, '1');
    await source.search(query, cursor: page.nextCursor, cancel: CancelSignal());
    await source.loadTorrent(page.releases.single, cancel: CancelSignal());
    expect(seen.map((r) => r.uri.host), ['1337x.to', 'api.knaben.org', 'api.knaben.org']);
  });

  test('a refusal and empty archive do not mean the film is missing', () async {
    final (dio, _) = fakeDio((r) => r.uri.host == '1337x.to'
        ? reply('Forbidden', status: 403) : reply('{"hits":[]}'));
    await expectLater(VideoIndexSource(dio, VideoIndex.one337)
        .search(query, cancel: CancelSignal()), throwsA(
      isA<SourceException>().having((e) => e.status, 'status', SourceStatus.blocked),
    ));
  });
}
