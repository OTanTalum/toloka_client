import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/source_adapters/jackett_source.dart';
import 'package:toloka_client/source_adapters/mybit_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/storage/release_json.dart';
import 'package:xml/xml.dart';

void main() {
  test('Only configured international indexers in the selection are offered', () {
    final xml = XmlDocument.parse('''
      <indexers>
        <indexer id="nyaasi" configured="true"><title>Nyaa.si</title></indexer>
        <indexer id="yts" configured="false"/>
        <indexer id="all"><title>1337x</title></indexer>
        <indexer id="../test"><title>YTS</title></indexer>
        <indexer id="other"><title>Other</title></indexer>
      </indexers>''');
    expect(configuredIndexers(xml.rootElement), {'nyaasi': 'Nyaa'});
    expect(jackettNames.toSet(), hasLength(32));
  });

  test('No remote plaintext or embedded credentials', () {
    expect(jackettBase('https://example.org/jackett').path, '/jackett/');
    for (final value in ['http://example.org', 'https://user@host', 'https://host/?key=x']) {
      expect(() => jackettBase(value), throwsFormatException);
    }
  });

  test('myBit separates search results from unrelated links', () {
    final page = parseMyBit('''
      <a href="/load/filmi/other/9-1-0-13">Unrelated</a>
      <div class="eTitle">
        <a href="/load/filmi/test/9-1-0-14">Фільм</a>
        <a href="/load/filmi/test/9-1-0-14">Фільм</a>
        <a href="https://other.invalid/load/filmi/test/9-1-0-15">Test</a>
        <a href="/load/music/9-1-0-16">Music</a>
      </div>''');
    final release = page.releases.single;
    expect(release.id, '14');
    expect(myBitDownload('<a href="/load/0-0-0-14-20">Завантажити торрент</a>',
        release.sourceUrl)?.path, '/load/0-0-0-14-20');
    expect(myBitDownload('<a href="//other.invalid/file.torrent">file</a>',
        release.sourceUrl), isNull);
  });

  test('Jackett resolves a cached result without saving the API key', () async {
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => host.close(force: true));
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    final url = 'http://127.0.0.1:${host.port}/proxy/';
    const magnet = 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567';
    final requests = <Uri>[];
    host.listen((request) async {
      requests.add(request.uri);
      final res = request.response;
      if (request.uri.path.endsWith('/download')) {
        res.statusCode = 302;
        res.headers.set('location', magnet);
      } else {
        res.write('''<rss xmlns:torznab="http://torznab.com/schemas/2015/feed">
          <channel><item><title>Sintel (2010) 1080p</title>
          <enclosure length="200" url="${url}download?apikey=secret"/>
          <torznab:attr name="seeders" value="12"/>
          </item><item><title>External</title>
          <link>https://other.invalid/download</link></item></channel></rss>''');
      }
      await res.close();
    });
    final source = JackettSource(dio, Jackett(jackettBase(url), 'secret'), 'yts', 'YTS');
    final page = await source.search(SearchQuery(title: 'Sintel'), cancel: CancelSignal());
    final item = page.releases.single;
    expect(item.seeders, 12);
    expect(item.sizeBytes, 200);
    expect(item.year, 2010);
    final saved = releaseToJson(item);
    expect(jsonEncode(saved), isNot(contains('secret')));
    final data = await source.loadTorrent(releaseFromJson(saved), cancel: CancelSignal());
    expect(data.magnet.toString(), magnet);
    expect(requests, hasLength(3));
    expect(requests.first.path, '/proxy/api/v2.0/indexers/yts/results/torznab/api');
    expect(requests[1].queryParameters['q'], 'Sintel');
  });
}
