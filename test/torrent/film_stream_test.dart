import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/torrent/film_stream.dart';
import 'package:toloka_client/torrent/torrent_data.dart';
import 'package:toloka_client/torrent/torrent_player.dart';

/// Рушій, який записує виклики й віддає субтитри, коли їх «докачано».
class _Engine {
  final calls = <String>[];
  final subtitles = <int, Uint8List>{};
  Completer<void>? slowSubtitle;

  Future<Object?> call(
    String method, [
    Map<String, Object?> arguments = const {},
  ]) async {
    calls.add(method == 'stream' ? 'stream ${arguments['index']}' : method);
    switch (method) {
      case 'open':
        return [_file(0, 'Show.S01E01.mkv'), _file(1, 'Show.S01E02.mkv')];
      case 'subtitles':
        return [
          _file(2, 'Show.S01E01.uk.srt'),
          _file(3, 'Show.S01E01.en.srt'),
          _file(4, 'Show.S01E02.uk.srt'),
        ];
      case 'stream':
        return 'http://127.0.0.1/${arguments['index']}';
      case 'subtitle':
        await slowSubtitle?.future;
        return subtitles[arguments['index']];
    }
    return null;
  }

  Map<String, Object> _file(int index, String name) => {
    'index': index,
    'name': name,
    'path': name,
    'size': 1000,
  };
}

final _text = utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nПривіт\n');

void main() {
  late _Engine engine;
  late FilmStream film;
  var now = DateTime(2026);

  setUp(() {
    engine = _Engine();
    film = FilmStream(
      TorrentPlayer(engine.call),
      title: 'Show',
      now: () => now,
    );
  });

  final data = MagnetData(Uri.parse('magnet:?xt=urn:btih:abc'));

  test('старий перегляд не зупиняє вже відкритого нового', () async {
    final player = TorrentPlayer(engine.call);
    final first = FilmStream(player, title: 'First');
    final second = FilmStream(player, title: 'Second');
    await first.open(data);
    await second.open(data);
    engine.calls.clear();
    await first.close();
    expect(engine.calls, isEmpty);
    await second.close();
    expect(engine.calls, ['close']);
  });

  test('торент відкривається знову лише для другого файлу', () async {
    final videos = await film.open(data);
    expect('${await film.start(videos[0])}', 'http://127.0.0.1/0');
    expect(engine.calls, ['open', 'subtitles', 'stream 0']);

    engine.calls.clear();
    await film.start(videos[1]);
    expect(engine.calls, ['open', 'subtitles', 'stream 1']);

    // Після збою рушія — той самий файл.
    engine.calls.clear();
    await film.start(videos[1]);
    expect(engine.calls, ['open', 'subtitles', 'stream 1']);
  });

  test('субтитри віддаються по одному разу, щойно докачалися', () async {
    final videos = await film.open(data);
    await film.start(videos[0]);
    expect(await film.readySubtitles(), isEmpty);
    expect(film.waitsForSubtitles, isTrue);

    engine.subtitles[2] = _text;
    expect((await film.readySubtitles()).single.text, contains('Привіт'));
    expect(await film.readySubtitles(), isEmpty);
    expect(film.waitsForSubtitles, isTrue);

    engine.subtitles[3] = _text;
    expect(await film.readySubtitles(), hasLength(1));
    expect(film.waitsForSubtitles, isFalse);
  });

  test('субтитри попередньої серії не потрапляють до наступної', () async {
    final videos = await film.open(data);
    await film.start(videos[0]);
    engine.subtitles.addAll({2: _text, 3: _text, 4: _text});
    engine.slowSubtitle = Completer();
    final late = film.readySubtitles();
    await film.start(videos[1]);
    engine.slowSubtitle!.complete();
    expect(await late, isEmpty);
    expect(await film.readySubtitles(), hasLength(1));
  });

  test('повторний збій за хвилину вже не виправляють', () {
    expect(film.mayRecover(), isTrue);
    now = now.add(const Duration(seconds: 59));
    expect(film.mayRecover(), isFalse);
    now = now.add(const Duration(seconds: 1));
    expect(film.mayRecover(), isTrue);
  });
}
