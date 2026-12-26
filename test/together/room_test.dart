import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/together/room_follower.dart';
import 'package:toloka_client/together/room_session.dart';
import 'package:toloka_client/together/room_view.dart';
import 'package:toloka_client/together/server_clock.dart';

import 'fake_room.dart';
import 'sim_video.dart';

Future<void> until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue);
}

void main() {
  group('годинник', () {
    var local = 0;
    late ServerClock clock;
    setUp(() {
      local = 0;
      clock = ServerClock(() => local);
    });

    /// Обмін, де справжня різниця з сервером — [ahead].
    void exchange(int ahead, {required int there, required int back}) {
      final sent = local;
      final received = sent + there + ahead;
      local += there + back;
      clock.add(
        sent: sent,
        received: received,
        answered: received,
        arrived: local,
      );
    }

    test('найшвидший обмін найточніший', () {
      exchange(5000, there: 20, back: 20);
      exchange(5000, there: 400, back: 30);
      expect(clock.now - local, 5000);
      exchange(5000, there: 5, back: 300);
      expect(clock.now - local, 5000);
    });

    test('після сну пристрою старі заміри не діють', () {
      for (var i = 0; i < 12; i++) {
        exchange(5000, there: 10, back: 10);
      }
      // Телефон проспав 90 секунд, а зв'язок тепер гірший.
      exchange(95000, there: 200, back: 260);
      expect(clock.now - local, closeTo(95000, 230));
    });
  });

  test('дію повторено, якщо сервер забув глядача', () async {
    final server = FakeRoom();
    final session = await server.join();
    addTearDown(session.dispose);
    server.forgotten = true;
    expect(await session.pause(const Duration(minutes: 5)), isTrue);
    expect(server.commands.single['kind'], 'pause');
    server
      ..problem = RoomProblem.offline
      ..push();
  });

  test('після сну відео стає на справжню хвилину кімнати', () async {
    final server = FakeRoom()
      ..playing = true
      ..running = true;
    final session = await server.join();
    var away = true;
    final watch = Stopwatch()..start();
    final video = SimVideo(now: () => watch.elapsedMilliseconds);
    final follower = RoomFollower(session, isAway: () => away)
      ..attach(video, filmSeq: 1);
    addTearDown(() {
      follower.dispose();
      video.close();
      session.dispose();
      server
        ..problem = RoomProblem.offline
        ..push();
    });
    await until(() => server.reports.lastOrNull?['state'] == 'away');
    server
      ..now += 90000
      ..slept = 90000
      ..reports.clear();
    away = false;
    // Почалося на нулі, тепер на сервері 190-та секунда.
    await until(() => (video.position.inSeconds - 190).abs() < 3);
    expect(video.seeks, 1);
  });

  test('перемотка перед зміною серії не блокує наступну', () async {
    final server = FakeRoom();
    final session = await server.join();
    final watch = Stopwatch()..start();
    final video = SimVideo(now: () => watch.elapsedMilliseconds);
    final follower = RoomFollower(session, isAway: () => false)
      ..attach(video, filmSeq: 1);
    addTearDown(() {
      follower.dispose();
      video.close();
      session.dispose();
      server
        ..problem = RoomProblem.offline
        ..push();
    });
    await follower.seek(const Duration(minutes: 5));
    follower.detach();
    server.reports.clear();
    follower.attach(video, filmSeq: 1);
    await until(() => server.reports.lastOrNull?['state'] == 'ready');
  });

  test('чужим адресам у описі фільму не довіряють', () {
    RoomFilm? film(Map<String, Object?> changes) {
      final json = roomFilm.toJson();
      final release = json['release']! as Map<String, Object?>;
      return RoomFilm.fromJson({
        ...json,
        'release': {...release, ...changes},
      });
    }

    String? page(Map<String, Object?> changes) =>
        film(changes)?.release.sourceUrl.toString();
    const bad = {
      'sourceUrl': 'https://www.mazepa.to/login.php?logout=1',
      'previewUrl': 'https://example.com/spy.png',
    };
    expect(page({...bad, 'source': 'toloka'}), 'https://toloka.to/t1');
    expect(page({...bad, 'source': 'utp'}), 'https://utp.to/torrents/1');
    expect(
      page({...bad, 'source': 'mazepa'}),
      'https://www.mazepa.to/viewtopic.php?t=1',
    );
    expect(film(bad)!.release.previewUrl, isNull);
    expect(film({'source': 'other'}), isNull);
    expect(film({'id': '../logout'}), isNull);
  });

  test('незрозуміла відповідь під час повернення не зупиняє кімнати', () async {
    final server = FakeRoom();
    await server.join();
    var broken = false;
    final session = await RoomSession.join(
      (path, body, {required timeout}) async {
        if (broken && path.endsWith('/join')) {
          broken = false;
          return const {'unexpected': 1};
        }
        return server.call(path, body, timeout: timeout);
      },
      secret: server.secret,
      name: 'Оля',
      clock: server.clock,
    );
    addTearDown(() {
      session.dispose();
      server
        ..problem = RoomProblem.offline
        ..push();
    });
    broken = true;
    server
      ..forgotten = true
      ..push();
    await until(() => !broken && !server.forgotten);
    server
      ..playing = true
      ..push();
    await until(() => session.view.playing);
  });

  test('від’єднаний пристрій виходить із кімнати', () async {
    final server = FakeRoom();
    await server.join();
    var removed = false;
    final session = await RoomSession.join(
      (path, body, {required timeout}) async {
        if (removed && path.endsWith('/join')) {
          throw const RoomException(RoomProblem.removed);
        }
        return server.call(path, body, timeout: timeout);
      },
      secret: server.secret,
      name: 'Оля',
      clock: server.clock,
    );
    addTearDown(session.dispose);
    removed = true;
    server
      ..forgotten = true
      ..push();
    await until(() => session.closed);
  });
}
