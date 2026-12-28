import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/together/room_session.dart';
import 'package:toloka_client/together/room_view.dart';
import 'package:toloka_client/torrent/torrent_data.dart';
import 'package:toloka_client/torrent/torrent_player.dart';
import 'package:toloka_client/ui/common/device.dart';
import 'package:toloka_client/ui/player/player_page.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/together/room_providers.dart';

import '../together/fake_room.dart';
import 'fake_player.dart';
import 'pump_app.dart';

/// Другу серію вдається відкрити не одразу.
class _Engine extends FakePlayer {
  bool broken = true;

  @override
  Future<Uri> stream(
    int fileIndex, {
    List<int> subtitles = const [],
    int? limit,
  }) async {
    if (fileIndex == 7 && broken) throw PlatformException(code: 'engine');
    return Uri.parse('http://127.0.0.1/$fileIndex');
  }

  @override
  Future<TorrentStats> stats() async => (
    downloadRate: 0,
    peers: 1,
    progress: 0.5,
    chunked: false,
    ahead: 0,
    error: null,
    tracker: null,
  );
}

void main() {
  testWidgets('після збою відкривається серія, яку дивляться інші', (
    tester,
  ) async {
    RoomFilm episode(String name) => RoomFilm(
      group: roomFilm.group,
      release: roomFilm.release,
      fileName: name,
    );
    final engine = _Engine();
    final video = ScriptedPlayer();
    final db = memoryDatabase();
    addTearDown(db.close);
    final server = FakeRoom()..film = episode('S01E01.mkv');
    final session = (await tester.runAsync(server.join))!;

    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          serverUrlProvider.overrideWith((_) => null),
          isTvProvider.overrideWithValue(true),
          isDesktopProvider.overrideWithValue(false),
          torrentPlayerProvider.overrideWithValue(engine),
          torrentLoaderProvider.overrideWithValue(
            (_) async => MagnetData(Uri.parse('magnet:?xt=urn:btih:abc')),
          ),
          playerFactoryProvider.overrideWithValue((_) => video.player),
        ],
        child: MaterialApp(
          home: PlayerPage(
            group: roomFilm.group,
            release: roomFilm.release,
            fileName: 'S01E01.mkv',
            room: session,
          ),
        ),
      ),
    );
    await settle();
    expect(video.opened.single.uri, 'http://127.0.0.1/3');

    await tester.runAsync(() => server.show(episode('S01E02.mkv')));
    server
      ..filmSeq = 2
      ..push();
    await settle();
    expect(find.text('Спробувати ще'), findsOne);

    engine.broken = false;
    await tester.tap(find.text('Спробувати ще'));
    await settle();
    expect(video.opened, hasLength(2));
    expect(video.opened.last.uri, 'http://127.0.0.1/7');

    server
      ..problem = RoomProblem.offline
      ..push();
    await tester.pumpWidget(const SizedBox());
    await settle();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('якщо кімнати не створено, фільм грає далі', (tester) async {
    final video = ScriptedPlayer();
    final db = memoryDatabase();
    addTearDown(db.close);
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          serverUrlProvider.overrideWith((_) => null),
          isTvProvider.overrideWithValue(true),
          isDesktopProvider.overrideWithValue(false),
          torrentPlayerProvider.overrideWithValue(_Engine()),
          torrentLoaderProvider.overrideWithValue(
            (_) async => MagnetData(Uri.parse('magnet:?xt=urn:btih:abc')),
          ),
          playerFactoryProvider.overrideWithValue((_) => video.player),
          roomServerProvider.overrideWith(
            (_) => (
              url: Uri.parse('http://a.test:8787'),
              call: (path, body, {required timeout}) async {
                calls++;
                throw const RoomException(RoomProblem.offline);
              },
            ),
          ),
        ],
        child: MaterialApp(
          home: PlayerPage(
            group: roomFilm.group,
            release: roomFilm.release,
            fileName: 'S01E01.mkv',
            together: true,
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(calls, 1);
    expect(video.player.state.playing, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
