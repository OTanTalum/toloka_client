// Перевіряє спільний перегляд зі справжнім сервером у реальному часі:
//   go run . -data /tmp/rooms   # у kinotoloka-server
//   ROOM_SERVER=http://127.0.0.1:8787 flutter test test/together/live_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' hide Hash;
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/together/room_follower.dart';
import 'package:toloka_client/together/room_session.dart';
import 'package:toloka_client/together/room_view.dart';

import 'sim_video.dart';

final _server = Platform.environment['ROOM_SERVER'];
final _random = Random();
final _watch = Stopwatch()..start();

String _text(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// Мережа одного глядача: затримка й обриви.
class Link {
  Link({this.latency = 60});

  final int latency;
  bool down = false;
  final _http = HttpClient();
  late final Future<SimpleKeyPair> _pair = Ed25519().newKeyPair();
  final _device = [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  Future<void> _travel() => Future.delayed(
    Duration(milliseconds: latency + _random.nextInt(latency)),
  );

  Future<Map<String, Object?>> call(
    String path,
    Map<String, Object?> body, {
    required Duration timeout,
  }) async {
    await _travel();
    if (down) {
      await Future<void>.delayed(const Duration(seconds: 1));
      throw const RoomException(RoomProblem.offline);
    }
    final pair = await _pair;
    final data = utf8.encode(jsonEncode(body));
    final account = _text((await pair.extractPublicKey()).bytes);
    final time = '${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    final signature = await Ed25519().sign(
      utf8.encode(
        [
          'kinotoloka-2',
          'POST',
          path,
          account,
          _device,
          time,
          sha256.convert(data),
        ].join('\n'),
      ),
      keyPair: pair,
    );
    final request = await _http.postUrl(Uri.parse('$_server$path'));
    request.headers
      ..set('X-Account', account)
      ..set('X-Device', _device)
      ..set('X-Time', time)
      ..set('X-Signature', _text(signature.bytes));
    request.add(data);
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    await _travel();
    if (down) throw const RoomException(RoomProblem.offline);
    return switch (response.statusCode) {
      200 => jsonDecode(text) as Map<String, Object?>,
      404 => throw const RoomException(RoomProblem.notFound),
      _ => throw StateError('$path: ${response.statusCode} $text'),
    };
  }
}

class Viewer {
  Viewer(this.link, this.session, {double speed = 10})
    : video = SimVideo(now: () => _watch.elapsedMilliseconds, speed: speed) {
    follower = RoomFollower(session, isAway: () => away)
      ..attach(video, filmSeq: session.filmSeq);
    addTearDown(() async {
      follower.dispose();
      video.close();
      await session.leave();
      session.dispose();
    });
  }

  final Link link;
  final RoomSession session;
  final SimVideo video;
  late final RoomFollower follower;
  bool away = false;
}

final _release = describeRelease(
  id: '1',
  source: 'utp',
  title: 'Дюна / Dune (2021) 1080p',
  sourceUrl: Uri.parse('https://example.com/1'),
);

Future<Viewer> host({double speed = 10}) async {
  final link = Link();
  return Viewer(
    link,
    await RoomSession.create(
      link.call,
      film: RoomFilm(
        group: groupReleases([_release]).single,
        release: _release,
        fileName: 'Film.mkv',
      ),
      position: const Duration(minutes: 10),
      name: 'Оля',
    ),
    speed: speed,
  );
}

Future<Viewer> guest(Viewer host, {double speed = 10, int latency = 60}) async {
  final link = Link(latency: latency);
  return Viewer(
    link,
    await RoomSession.join(
      link.call,
      secret: host.session.secret,
      name: 'Тарас',
    ),
    speed: speed,
  );
}

Future<void> pass(double seconds) =>
    Future.delayed(Duration(milliseconds: (seconds * 1000).round()));

Future<void> until(
  String what,
  bool Function() done, {
  int seconds = 15,
}) async {
  for (var i = 0; i < seconds * 50; i++) {
    if (done()) return;
    await pass(0.02);
  }
  fail('не дочекалися: $what');
}

/// Найбільша різниця між глядачами за [seconds] секунд.
Future<int> spread(List<Viewer> viewers, double seconds) async {
  var worst = 0;
  for (var i = 0; i < seconds * 50; i++) {
    final places = [for (final v in viewers) v.video.position.inMilliseconds];
    worst = max(worst, places.reduce(max) - places.reduce(min));
    await pass(0.02);
  }
  return worst;
}

void main() {
  final skip = _server == null ? 'потрібен ROOM_SERVER' : false;

  test(
    'усі сценарії',
    () async {
      HttpOverrides.global = null;
      await Future.wait([
        _together(),
        _stall(),
        _skip(),
        _offline(),
        _late(),
        _digits(),
        _away(),
        _slowForever(),
      ]);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

Future<void> _together() async {
  final a = await host();
  final b = await guest(a, latency: 150);
  final c = await guest(a, latency: 30);
  final all = [a, b, c];
  expect(b.session.film!.group.name, 'Дюна');
  await until('усі готові', () => a.session.view.members.every((m) => m.ready));
  await a.follower.play();
  await until('старт', () => all.every((v) => v.video.playing));
  await pass(1.5);
  final playing = await spread(all, 4);
  await b.follower.pause();
  await until('пауза', () => all.every((v) => !v.video.playing));
  await pass(1);
  final paused = await spread(all, 0.2);
  await c.follower.seek(const Duration(minutes: 50));
  await a.follower.play();
  await until('старт', () => all.every((v) => v.video.playing));
  await pass(2);
  final after = await spread(all, 3);
  expect(a.video.position.inMinutes, 50);
  printOnFailure('$playing $paused $after');
  // ignore: avoid_print
  print('разом: грає $playing мс, пауза $paused мс, після перемотки $after мс');
  expect(playing, lessThan(200));
  expect(paused, lessThan(350));
  expect(after, lessThan(200));
}

Future<Viewer> _started(Viewer a, {double speed = 10}) async {
  final b = await guest(a, speed: speed);
  await until('готові', () => a.session.view.members.every((m) => m.ready));
  await a.follower.play();
  await until('старт', () => a.video.playing && b.video.playing);
  await pass(1.5);
  return b;
}

Future<void> _stall() async {
  final a = await host();
  final b = await _started(a, speed: 1.5);
  b.video.speed = 0;
  await until('усі чекають', () => a.session.view.waiting, seconds: 20);
  final stopped = b.video.position;
  await until('пауза в інших', () => !a.video.playing);
  expect(a.session.wait!.others.single.state, ViewerState.stalled);
  expect(b.session.wait!.me, isTrue);
  await pass(1);
  // Повернулися туди, де відео зависло.
  expect((a.video.position - stopped).inMilliseconds.abs(), lessThan(500));
  b.video.speed = 8;
  await until('далі самі', () => a.video.playing && b.video.playing);
  await pass(2);
  final apart = await spread([a, b], 2);
  // ignore: avoid_print
  print('зависання: після нього $apart мс');
  expect(apart, lessThan(200));
}

Future<void> _skip() async {
  final a = await host();
  final b = await _started(a, speed: 1.5);
  b.video.speed = 0;
  await until('чекають', () => a.session.view.waiting, seconds: 20);
  expect(a.session.wait!.canSkip, isFalse);
  await until('можна не чекати', () => a.session.wait!.canSkip);
  await a.follower.play();
  await until('далі без того, хто відстав', () => a.video.playing);
  await pass(4);
  expect(a.session.view.running, isTrue);
  b.video.speed = 12;
  await until(
    'наздогнав',
    () => a.session.view.members.every((m) => m.awaited),
    seconds: 25,
  );
  await pass(1.5);
  final apart = await spread([a, b], 2);
  // ignore: avoid_print
  print('без очікування: наздогнав, $apart мс, перемоток ${b.video.seeks}');
  expect(apart, lessThan(400));
}

Future<void> _offline() async {
  final a = await host();
  final b = await _started(a);
  b.link.down = true;
  final seen = <bool>{};
  for (var i = 0; i < 110; i++) {
    seen.add(a.video.playing && b.video.playing);
    await pass(0.1);
  }
  expect(seen, {true}, reason: 'без зв’язку з сервером фільм іде далі');
  expect(b.session.online, isFalse);
  expect(a.session.view.members.last.lost, isTrue);
  // Доки зв'язку немає, решта перемотала.
  await a.follower.seek(const Duration(minutes: 30));
  await until('решта далі', () => a.video.position.inMinutes == 30);
  b.link.down = false;
  await until('повернувся', () => b.video.position.inMinutes == 30);
  await pass(3);
  expect(await spread([a, b], 1), lessThan(400));
}

Future<void> _late() async {
  final a = await host();
  await until('готовий', () => a.session.view.members.single.ready);
  await a.follower.play();
  await until('старт', () => a.video.playing);
  await pass(5);
  final b = await guest(a, speed: 6);
  await until('наздогнав', () => b.session.view.self!.awaited);
  expect(a.session.view.running, isTrue);
  await pass(2);
  final apart = await spread([a, b], 2);
  // ignore: avoid_print
  print('запізнився: $apart мс, перемоток ${b.video.seeks}');
  expect(apart, lessThan(300));
  expect(a.video.seeks, lessThanOrEqualTo(1));
}

Future<void> _digits() async {
  final a = await host();
  a.session.inviting = true;
  await until('цифри', () => a.session.view.code != null);
  final link = Link();
  final b = Viewer(
    link,
    await RoomSession.joinByCode(
      link.call,
      code: a.session.view.code!,
      name: 'Їжак',
    ),
  );
  expect(b.session.secret.text, a.session.secret.text);
  expect(b.session.film!.fileName, 'Film.mkv');
  await until(
    'ім’я',
    () => a.session.view.members.map(a.session.nameOf).contains('Їжак'),
  );
}

Future<void> _away() async {
  final a = await host();
  final b = await _started(a);
  b.away = true;
  await b.video.pause();
  await until('чекають', () => a.session.view.waiting);
  await until('можна не чекати', () => a.session.wait!.canSkip);
  b.away = false;
  await until('далі', () => a.video.playing && b.video.playing);
  // Далі без того, хто вийшов, а він потім наздоганяє.
  b.away = true;
  await b.video.pause();
  await until('можна', () => a.session.wait?.canSkip ?? false);
  await a.follower.play();
  await until('далі', () => a.video.playing);
  await pass(4);
  b.away = false;
  await until('наздогнав', () => b.session.view.self!.awaited);
}

/// Інтернет повільніший за фільм: зупинки мають рідшати, а не частішати.
Future<void> _slowForever() async {
  final a = await host();
  final b = await _started(a, speed: 0.8);
  var waits = 0;
  var waiting = false;
  a.session.addListener(() {
    if (a.session.view.waiting && !waiting) waits++;
    waiting = a.session.view.waiting;
  });
  await pass(45);
  // ignore: avoid_print
  print(
    'повільний інтернет: зупинок за 45 с — $waits, зависань ${b.video.stalls}',
  );
  expect(waits, lessThan(4));
}
