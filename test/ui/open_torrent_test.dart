import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/torrent/own_torrents.dart';
import 'package:toloka_client/torrent/torrent_data.dart';
import 'package:toloka_client/torrent/torrent_player.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/library/open_torrent.dart';
import 'package:toloka_client/ui/player/player_page.dart';

import 'pump_app.dart';

final _file = utf8.encode(
  'd4:infod6:lengthi1e4:name19:Dune.2021.1080p.mkv'
  '12:piece lengthi1e6:pieces0:ee',
);

/// Запам'ятовує торенти, які відкрив плеєр.
class _Player extends FakePlayer {
  final opened = <TorrentData>[];

  @override
  Future<List<TorrentVideo>> open(TorrentData data, {required String title}) {
    opened.add(data);
    return super.open(data, title: title);
  }
}

void main() {
  Future<_Player> open(WidgetTester tester, TorrentPicker picker) async {
    final player = _Player();
    await pumpApp(
      tester,
      player: player,
      overrides: [torrentPickerProvider.overrideWithValue(picker)],
    );
    await openTab(tester, 'Моє');
    await tester.tap(find.text('Відкрити торент-файл'));
    await tester.pumpAndSettle();
    return player;
  }

  testWidgets('вибраний торент-файл відкривається в плеєрі', (tester) async {
    final player = await open(tester, () async => _file);
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(find.text('Dune'), findsOneWidget);
    expect(find.text('Сезон 1, серія 1'), findsOneWidget);
    expect((player.opened.single as TorrentFileData).bytes, _file);
  });

  testWidgets('без вибору нічого не відбувається', (tester) async {
    await open(tester, () async => null);
    expect(find.byType(PlayerPage), findsNothing);
    expect(find.text('Відкрити торент-файл'), findsOneWidget);
  });

  testWidgets('інший чи завеликий файл не відкривається', (tester) async {
    for (final bytes in [
      utf8.encode('not a torrent'),
      Uint8List(OwnTorrents.maxBytes + 1),
    ]) {
      await open(tester, () async => bytes);
      expect(find.byType(PlayerPage), findsNothing);
      expect(find.textContaining('Це не торент-файл'), findsOneWidget);
    }
  });

  testWidgets('пояснює, що файл нічим вибрати', (tester) async {
    await open(tester, () => throw PlatformException(code: 'no_picker'));
    expect(find.textContaining('немає застосунку для вибору'), findsOneWidget);
  });

  testWidgets('перегляд продовжується з історії, очищення видаляє файл', (
    tester,
  ) async {
    final database = memoryDatabase();
    addTearDown(database.close);
    final release = ownRelease(TorrentFileData.parse(_file));
    final own = MemoryTorrents()..files[release.id] = _file;
    final store = LibraryStore(database);
    await store.saveEntry(
      WatchEntry(
        group: groupReleases([release]).single,
        release: release,
        fileName: 'S01E01.mkv',
        position: const Duration(minutes: 40),
        duration: const Duration(minutes: 100),
        watchedAt: DateTime.now(),
      ),
    );
    // На іншому пристрої файлу немає, тож серверу про нього не кажемо.
    expect((await store.historyChanges())['entries'], isEmpty);
    expect(await store.ownTorrents(), {release.id});

    final player = _Player();
    await pumpApp(tester, database: database, player: player, ownTorrents: own);
    await tester.tap(find.byType(WideTile));
    await tester.pumpAndSettle();
    expect(player.opened, hasLength(1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await openTab(tester, 'Моє');
    await tester.tap(find.text('Очистити історію'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Очистити'));
    await tester.pumpAndSettle();
    expect(own.files, isEmpty);
  });
}
