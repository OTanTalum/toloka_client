import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/storage/credentials.dart';
import 'package:toloka_client/update/updater.dart';

import '../sources/fake_http.dart';

const _asset = 'toloka-arm64.apk';

String _release(List<int> file, {String version = '1.2.0', String? digest}) =>
    jsonEncode({
      'tag_name': 'v$version',
      'assets': [
        {'name': 'toloka-setup.exe', 'digest': null},
        {
          'name': _asset,
          'digest': digest ?? 'sha256:${sha256.convert(file)}',
          'browser_download_url': 'https://github.test/$_asset',
        },
      ],
    });

Matcher _fails(SourceStatus status) =>
    throwsA(isA<SourceException>().having((e) => e.status, 'status', status));

class _BrokenStore implements TokenStore {
  @override
  Future<String?> read() => throw PlatformException(code: 'keystore');
  @override
  Future<void> write(String? token) => throw UnimplementedError();
}

void main() {
  final apk = utf8.encode('новий apk');
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('updater'));
  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  (Updater, List<Seen>) updater(ResponseBody Function(Seen) respond) {
    final (dio, seen) = fakeDio(respond);
    return (Updater(dio, _asset, directory: () async => directory), seen);
  }

  test('версії порівнюються почислово', () {
    expect(isNewer('1.10.0', '1.9.3'), isTrue);
    expect(isNewer('1.1', '1.1.0'), isFalse);
    expect(isNewer('1.1.1', '1.1'), isTrue);
    expect(isNewer('1.0.9', '1.1.0'), isFalse);
    expect(isNewer('1.1.0', '1.1.0+2'), isFalse);
  });

  test('новіший реліз знайдено, такий самий і старіший — ні', () async {
    final (source, _) = updater((_) => reply(_release(apk)));
    expect((await source.check('1.1.0'))?.version, '1.2.0');
    expect(await source.check('1.2.0'), isNull);
    expect(await source.check('1.3.0'), isNull);
  });

  test('відповіді без придатного релізу', () async {
    Updater answering(Object body, [int status = 200]) =>
        updater((_) => reply(body, status: status)).$1;
    expect(await answering('{}', 404).check('1.0.0'), isNull);
    await expectLater(
      answering('{}', 403).check('1.0.0'),
      _fails(SourceStatus.rateLimited),
    );
    for (final body in [
      'не json',
      '{}',
      '{"tag_name": "v9.0.0", "assets": []}',
      _release(apk, digest: 'md5:00'),
    ]) {
      await expectLater(
        answering(body).check('1.0.0'),
        _fails(SourceStatus.parseError),
      );
    }
  });

  test('файл качається один раз', () async {
    final (source, seen) = updater(
      (r) => reply(r.uri.host == 'github.test' ? apk : _release(apk)),
    );
    final update = (await source.check('1.0.0'))!;
    final file = await source.download(update);
    expect(file.readAsBytesSync(), apk);
    await source.download(update);
    expect(seen.where((r) => r.uri.host == 'github.test'), hasLength(1));

    await source.clear();
    expect(directory.existsSync(), isFalse);
  });

  test('пошкоджений файл не встановлюється', () async {
    final (source, _) = updater(
      (r) => reply(r.uri.host == 'github.test' ? 'інше' : _release(apk)),
    );
    final update = (await source.check('1.0.0'))!;
    await expectLater(source.download(update), _fails(SourceStatus.failed));
    expect(directory.listSync(), isEmpty);
  });

  group('ключ TMDB', () {
    test('зашитий ключ переживає оновлення без ключа', () async {
      final store = MemoryStore();
      expect(await loadTmdbKey(store, bundled: 'abc'), 'abc');
      expect(await loadTmdbKey(store, bundled: ''), 'abc');
    });

    test('видалений ключ не повертається, а збій сховища не заважає', () async {
      expect(await loadTmdbKey(MemoryStore(''), bundled: 'abc'), '');
      expect(await loadTmdbKey(_BrokenStore(), bundled: 'abc'), 'abc');
    });
  });
}
