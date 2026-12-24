import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/torrent/desktop_engine.dart';
import 'package:toloka_client/torrent/torrent_data.dart';
import 'package:toloka_client/torrent/torrent_player.dart';

/// Процес, що відповідає на запити функцією [answer]; null — мовчить.
class _FakeProcess implements Process {
  _FakeProcess(Map<String, Object?>? Function(Map<String, Object?>) answer) {
    _input.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final request = jsonDecode(line) as Map<String, Object?>;
          requests.add(request);
          final response = answer(request);
          if (response == null) return;
          _output.add(
            utf8.encode('${jsonEncode({'id': request['id'], ...response})}\n'),
          );
        });
  }

  final requests = <Map<String, Object?>>[];
  final _input = StreamController<List<int>>();
  final _output = StreamController<List<int>>();

  void exit() => _output.close();

  @override
  late final stdin = IOSink(_input.sink);
  @override
  Stream<List<int>> get stdout => _output.stream;
  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Matcher failsWith(String code) =>
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', code));

  test('передає запити й розбирає відповіді', () async {
    final process = _FakeProcess(
      (request) => switch (request['method']) {
        'open' => {
          'result': [
            {'index': 3, 'name': 'Серія.mkv', 'path': 'a/Серія.mkv', 'size': 9},
          ],
        },
        // Ціле число замість дробового: JSON їх не розрізняє.
        'stats' => {
          'result': {
            'downloadRate': 5,
            'peers': 2,
            'progress': 1,
            'chunked': false,
            'ahead': 7,
            'error': null,
          },
        },
        'subtitle' => {'result': base64Encode(utf8.encode('Привіт'))},
        _ => {'result': null},
      },
    );
    final player = TorrentPlayer(
      DesktopEngine(start: () async => process).call,
    );
    final files = await player.open(
      MagnetData(Uri.parse('magnet:?xt=urn:btih:abc')),
      title: 'Фільм',
    );
    expect(files.single.name, 'Серія.mkv');
    expect((await player.stats()).progress, 1.0);
    expect(utf8.decode((await player.subtitle(1))!), 'Привіт');
    expect(process.requests.first['args'], {
      'title': 'Фільм',
      'magnet': 'magnet:?xt=urn:btih:abc',
    });
  });

  test('торент-файл іде в base64', () async {
    final process = _FakeProcess((_) => {'result': <Object>[]});
    await DesktopEngine(start: () async => process).call('open', {
      'torrent': Uint8List.fromList([1, 2, 3]),
    });
    expect(process.requests.single['args'], {'torrent': 'AQID'});
  });

  test('код помилки доходить разом із подробицями', () async {
    final engine = DesktopEngine(
      start: () async => _FakeProcess(
        (_) => {
          'error': 'no_space',
          'message': 'x',
          'details': {'needed': 2, 'free': 1},
        },
      ),
    );
    await expectLater(
      engine.call('stream'),
      throwsA(
        isA<PlatformException>()
            .having((e) => e.code, 'code', 'no_space')
            .having((e) => e.details, 'details', {'needed': 2, 'free': 1}),
      ),
    );
  });

  test('після падіння процесу наступний виклик запускає новий', () async {
    final started = <_FakeProcess>[];
    final engine = DesktopEngine(
      start: () async {
        final first = started.isEmpty;
        final process = _FakeProcess((_) => first ? null : {'result': 1});
        started.add(process);
        return process;
      },
    );
    final lost = expectLater(engine.call('stats'), failsWith('failed'));
    await pumpEventQueue();
    started.single.exit();
    await lost;
    expect(await engine.call('stats'), 1);
    expect(started, hasLength(2));
  });

  test(
    'без файлів рушія видно помилку, а закриття нічого не запускає',
    () async {
      var starts = 0;
      final engine = DesktopEngine(
        start: () {
          starts++;
          throw const ProcessException('java', []);
        },
      );
      await engine.call('close');
      expect(starts, 0);
      await expectLater(engine.call('open'), failsWith('failed'));
    },
  );
}
