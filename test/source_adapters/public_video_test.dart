import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/detail_search.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/title_metadata.dart';
import 'package:toloka_client/source_adapters/video_index_source.dart';

import '../sources/fake_http.dart';

const hash = '0123456789012345678901234567890123456789';
const other = 'abcdefabcdefabcdefabcdefabcdefabcdefabcd';

String row(int category, String title, String id) => '''
<tr><td><a class="uk-cat" href="?c=$category">Category</a>
<a href="/details.php?id=21">$title</a>
<a href="magnet:?xt=urn:btih:$id">magnet</a></td>
<td class="c-size">1 GiB</td><td class="c-seed">15</td></tr>''';

String table(String rows) => '<table class="uk-table"><tbody>$rows</tbody></table>';

void main() {
  test('Direct sources contribute to one film in details', () async {
    final (dio, seen) = fakeDio((r) => reply(r.uri.host == 'uindex.org'
        ? table(row(1, 'Sintel.2010.720p', hash))
        : jsonEncode({'torrents': [
            {'name': 'Sintel.2010.1080p.mkv', 'infohash': other, 'seeders': 2},
          ]})));
    final result = await detailSearch(
      target: TitleGroup.unreleased(names: ['Sintel'], year: 2010, kind: TitleKind.film),
      sources: [
        VideoIndexSource(dio, VideoIndex.uindex),
        VideoIndexSource(dio, VideoIndex.torrentsCsv),
      ],
      metadata: const TitleMetadata(), cancel: CancelSignal(), gap: Duration.zero,
    ).last;
    expect(seen.map((r) => r.uri.host).toSet(), {'uindex.org', 'torrents-csv.com'});
    expect(result.group?.releases.map((r) => r.source),
        unorderedEquals(['index_uindex', 'index_torrentscsv']));
  });

  test('UIndex accepts clips and drops invalid magnets and excluded categories', () async {
    final (dio, seen) = fakeDio((_) => reply(table(
      row(4, 'Clip.mp4', hash) + row(6, 'Excluded.mkv', other) +
      row(1, 'Invalid', 'bad') + row(3, 'Game.1080p', other),
    )));
    final source = VideoIndexSource(dio, VideoIndex.uindex);
    final page = await source.search(SearchQuery(title: 'Clip'), cancel: CancelSignal());
    expect(seen.single.uri.queryParameters['c'], '0');
    expect(page.releases.single.id, hash);
    expect(page.releases.single.sizeBytes, 1073741824);
    expect(page.releases.single.seeders, 15);
  });

  test('CSV handles short queries, repeated hashes and non-video', () async {
    final (dio, seen) = fakeDio((_) => reply(jsonEncode({'torrents': [
      for (final name in ['Clip.mp4', 'Clip.mp4'])
        {'name': name, 'infohash': hash},
      for (final name in ['Clip.1080p.exe', 'Clip.mp3', 'Clip.pdf'])
        {'name': name, 'infohash': other},
    ]})));
    final source = VideoIndexSource(dio, VideoIndex.torrentsCsv);
    await source.search(SearchQuery(title: 'Up'), cancel: CancelSignal());
    expect(seen, isEmpty);
    final page = await source.search(SearchQuery(title: 'Clip'), cancel: CancelSignal());
    expect(seen.single.uri.path, '/service/search');
    expect(page.releases.single.id, hash);
  });

  test('Broken responses are not successful empty searches', () async {
    final (dio, _) = fakeDio((_) => reply('<title>Just a moment...</title>'));
    for (final index in [VideoIndex.uindex, VideoIndex.torrentsCsv]) {
      await expectLater(VideoIndexSource(dio, index).search(
        SearchQuery(title: 'Sintel'), cancel: CancelSignal(),
      ), throwsA(isA<SourceException>()));
    }
  });
}
