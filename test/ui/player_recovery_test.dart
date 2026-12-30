import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/torrent/torrent_data.dart';
import 'package:toloka_client/torrent/torrent_player.dart';
import 'package:toloka_client/ui/common/device.dart';
import 'package:toloka_client/ui/player/player_page.dart';
import 'package:toloka_client/ui/providers.dart';

import 'fake_player.dart';
import 'pump_app.dart';

class _Engine extends FakePlayer {
  int opened = 0;
  bool crashed = false;

  @override
  Future<List<TorrentVideo>> open(
    TorrentData data, {
    required String title,
  }) async {
    opened++;
    crashed = false;
    return const [(index: 0, name: 'Film.mkv', path: 'Film.mkv', size: 1)];
  }

  @override
  Future<Uri> stream(
    int fileIndex, {
    List<int> subtitles = const [],
    int? limit,
  }) async => Uri.parse('http://127.0.0.1/$opened');

  @override
  Future<TorrentStats> stats() async {
    if (crashed) throw PlatformException(code: 'closed');
    return (
      downloadRate: 0,
      peers: 1,
      progress: 0.5,
      chunked: false,
      ahead: 0,
      error: null,
      tracker: null,
    );
  }
}

void main() {
  testWidgets('після збою рушія фільм іде далі з того самого місця', (
    tester,
  ) async {
    final engine = _Engine();
    final video = ScriptedPlayer();
    final db = memoryDatabase();
    addTearDown(db.close);
    final release = describeRelease(
      id: '1',
      source: 'demo',
      title: 'Дюна / Dune (2021) 1080p',
      sourceUrl: Uri.parse('https://example.com/1'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // На телевізорі сторінка не потребує текстури відео.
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
            group: groupReleases([release]).single,
            release: release,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(video.opened.single.uri, 'http://127.0.0.1/1');

    video.at(const Duration(minutes: 40), playing: true);
    await tester.pump(const Duration(seconds: 1));

    // Процес зник: потік обірвався, і плеєр загубив місце.
    engine.crashed = true;
    video.at(Duration.zero, playing: false);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.opened, 2);
    expect(video.opened, hasLength(2));
    expect(video.opened.last.uri, 'http://127.0.0.1/2');
    expect(video.opened.last.start, const Duration(minutes: 40));
    expect(video.played.last, isTrue);
    final history = await LibraryStore(db).history();
    expect(history.single.position, const Duration(minutes: 40));

    // Другий збій одразу після першого: повтори не допоможуть.
    video.at(const Duration(minutes: 41), playing: true);
    await tester.pump(const Duration(seconds: 1));
    engine.crashed = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.opened, 2);
    expect(find.textContaining('знову зупинився'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
