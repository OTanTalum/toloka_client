import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/torrent/torrent_data.dart';
import 'package:toloka_client/torrent/torrent_files.dart';

Release release({int size = 100}) => Release(
  id: '1/..',
  source: 's',
  title: 'Дюна',
  sizeBytes: size,
  sourceUrl: Uri.https('a.test'),
);

void main() {
  late Directory root;
  late TorrentFiles files;
  var now = DateTime.now();
  final data = TorrentFileData.parse(
    utf8.encode('d4:infod6:lengthi1e4:name1:a12:piece lengthi1e6:pieces0:ee'),
  );

  setUp(() async {
    now = DateTime.now();
    root = await Directory.systemTemp.createTemp();
    files = TorrentFiles(
      () async => Directory('${root.path}/files'),
      now: () => now,
    );
  });
  tearDown(() => root.delete(recursive: true));

  test('зберігає файл, але не для оновленої роздачі', () async {
    expect(await files.load(release()), isNull);
    await files.save(release(), data);
    expect((await files.load(release()))!.magnet, data.magnet);
    expect(await files.load(release(size: 200)), isNull);
    await files.remove(release());
    expect(await files.load(release()), isNull);
  });

  test('старий файл видаляється, magnet не зберігається', () async {
    await files.save(release(), data);
    now = now.add(const Duration(days: 2));
    expect(await files.load(release()), isNull);
    await files.save(release(), MagnetData(Uri.parse('magnet:?xt=a')));
    expect(await files.load(release()), isNull);
    await files.clear();
    await files.clear();
    expect(root.listSync(), isEmpty);
  });
}
