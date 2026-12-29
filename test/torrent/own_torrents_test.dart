import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/torrent/own_torrents.dart';
import 'package:toloka_client/torrent/torrent_data.dart';

Uint8List torrent(String name) => utf8.encode(
  'd4:infod6:lengthi1e4:name${utf8.encode(name).length}:$name'
  '12:piece lengthi1e6:pieces0:ee',
);

Release release(String name) =>
    ownRelease(TorrentFileData.parse(torrent(name)));

void main() {
  test('опис роздачі береться з назви в торент-файлі', () {
    final film = release('Dune.2021.1080p.mkv');
    expect(groupReleases([film]).single.name, 'Dune');
    expect((film.year, film.quality), (2021, Quality.fullHd1080));
    expect(film.sourceUrl, Uri.parse('urn:btih:${film.id}'));
    expect(film.id, hasLength(40));

    expect(groupReleases([release('Мій.фільм.avi')]).single.name, 'Мій фільм');
    expect(release('Severance S02 1080p').kind, TitleKind.series);
    expect(release('').title, isNotEmpty);
  });

  group('файли', () {
    late Directory root;
    late Directory directory;
    late OwnTorrents own;

    setUp(() async {
      root = await Directory.systemTemp.createTemp();
      directory = Directory('${root.path}/own');
      own = OwnTorrents(() async => directory);
    });
    tearDown(() => root.delete(recursive: true));

    test('зберігаються й читаються знову', () async {
      expect(await own.load(release('a.mkv')), isNull);
      await own.save(release('a.mkv'), torrent('a.mkv'));
      final loaded = await own.load(release('a.mkv')) as TorrentFileData?;
      expect(loaded!.bytes, torrent('a.mkv'));
      await own.clear();
      expect(await own.load(release('a.mkv')), isNull);
    });

    test('видаляються, коли фільму вже немає в історії', () async {
      await own.prune({});
      for (final name in ['a.mkv', 'b.mkv']) {
        await own.save(release(name), torrent(name));
      }
      for (final file in directory.listSync().cast<File>()) {
        file.setLastModifiedSync(
          DateTime.now().subtract(const Duration(days: 2)),
        );
      }
      await own.save(release('new.mkv'), torrent('new.mkv'));
      await own.prune({release('a.mkv').id});
      expect(await own.load(release('a.mkv')), isNotNull);
      expect(await own.load(release('b.mkv')), isNull);
      // Щойно відкритий ще не встиг потрапити в історію.
      expect(await own.load(release('new.mkv')), isNotNull);
    });
  });
}
