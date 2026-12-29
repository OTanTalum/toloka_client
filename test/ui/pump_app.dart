import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/main.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/icon_filter.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/tmdb.dart';
import 'package:toloka_client/storage/database.dart';
import 'package:toloka_client/torrent/own_torrents.dart';
import 'package:toloka_client/torrent/torrent_data.dart';
import 'package:toloka_client/torrent/torrent_files.dart';
import 'package:toloka_client/torrent/torrent_player.dart';
import 'package:toloka_client/ui/common/device.dart';
import 'package:toloka_client/ui/home/home_page.dart';
import 'package:toloka_client/ui/providers.dart';

/// Приймає лише пароль «ok»; без входу пошук недоступний.
class FakeAccount extends DemoSource implements AccountSource {
  bool signedIn = false;

  @override
  String get displayName => 'Тест';
  @override
  Future<void> verify() async {
    if (!signedIn) throw const SourceException(SourceStatus.authRequired);
  }

  @override
  Future<void> login(String username, String password) async {
    signedIn = password == 'ok';
    await verify();
  }

  @override
  Future<void> logout() async => signedIn = false;

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    await verify();
    return super.search(query, cancel: cancel);
  }

  @override
  Future<SourcePage> latest({required CancelSignal cancel}) async {
    await verify();
    return super.latest(cancel: cancel);
  }
}

/// Прозорий піксель замість зображень із мережі.
final testImage = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
  ),
);

/// Демонстраційні роздачі зі скріншотами в описі.
class FakeScreenshots extends DemoSource implements ScreenshotSource {
  const FakeScreenshots();

  @override
  Future<List<Screenshot>> findScreenshots(
    Release release, {
    required CancelSignal cancel,
  }) async => [
    if (release.id == 'dune-1080')
      for (final name in ['1', '2', '3'])
        (
          thumbnail: Uri.https('a.test', '/$name.jpg'),
          full: Uri.https('a.test', '/$name-full.png'),
        ),
  ];
}

/// Сайт віддає готовий magnet з особистим ключем в адресі трекера.
class KeyedMagnets extends DemoSource {
  const KeyedMagnets();

  @override
  Future<TorrentData> loadTorrent(
    Release release, {
    required CancelSignal cancel,
  }) async => MagnetData(
    Uri.parse('magnet:?xt=urn:btih:abc&tr=https://t.test/announce/0123abcd'),
  );
}

/// Не ходить у мережу й лишає всі зображення.
class KeepIcons implements IconFilter {
  const KeepIcons();

  @override
  Duration get timeout => Duration.zero;
  @override
  Future<List<Screenshot>> withoutIcons(
    List<Screenshot> images, {
    required CancelSignal cancel,
  }) async => images;
}

/// Тести інтерфейсу не чекають на справжній диск.
class NoTorrentFiles implements TorrentFiles {
  const NoTorrentFiles();

  @override
  Future<TorrentData?> load(Release release) async => null;
  @override
  Future<void> save(Release release, TorrentData data) async {}
  @override
  Future<void> remove(Release release) async {}
  @override
  Future<void> clear() async {}
}

/// Власні торент-файли в пам'яті.
class MemoryTorrents implements OwnTorrents {
  final files = <String, Uint8List>{};

  @override
  Future<void> save(Release release, Uint8List bytes) async =>
      files[release.id] = bytes;
  @override
  Future<TorrentData?> load(Release release) async =>
      switch (files[release.id]) {
        final bytes? => TorrentFileData.parse(bytes),
        null => null,
      };
  @override
  Future<void> prune(Set<String> watched) async {}
  @override
  Future<void> clear() async => files.clear();
}

class FakePlayer implements TorrentPlayer {
  const FakePlayer();

  @override
  Future<List<TorrentVideo>> open(
    TorrentData data, {
    required String title,
  }) async => [
    (index: 7, name: 'S01E02.mkv', path: 'S01E02.mkv', size: 2000000000),
    (index: 3, name: 'S01E01.mkv', path: 'S01E01.mkv', size: 1000000000),
  ];
  @override
  Future<List<TorrentFile>> subtitles() async => const [];
  @override
  Future<Uint8List?> subtitle(int fileIndex) async => null;
  @override
  Future<Uri> stream(
    int fileIndex, {
    List<int> subtitles = const [],
    int? limit,
  }) => throw PlatformException(
    code: 'no_space',
    details: {'needed': 65500000000, 'free': 4700000000},
  );
  @override
  Future<TorrentStats> stats() => throw UnimplementedError();
  @override
  Future<void> close() async {}
  @override
  Future<void> clearCache() async {}
}

AppDatabase memoryDatabase() {
  // Кожен тест має власну базу в пам'яті.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(NativeDatabase.memory());
}

Future<void> pumpApp(
  WidgetTester tester, {
  Size size = const Size(1280, 2400),
  double textScale = 1,
  bool tv = false,
  bool desktop = false,
  bool metered = false,
  Uri? serverUrl,
  LinkOpener? opener,
  List<ReleaseSource> sources = const [DemoSource()],
  AppDatabase? database,
  Tmdb? tmdb,
  ImageProvider Function(Uri url)? images,
  TorrentPlayer player = const FakePlayer(),
  Future<void> Function()? clearImages,
  OwnTorrents? ownTorrents,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final db = database ?? memoryDatabase();
  if (database == null) addTearDown(db.close);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        sourcesProvider.overrideWithValue(sources),
        databaseProvider.overrideWithValue(db),
        serverUrlProvider.overrideWith((_) => serverUrl),
        if (tmdb != null) tmdbProvider.overrideWithValue(tmdb),
        isTvProvider.overrideWithValue(tv),
        isDesktopProvider.overrideWithValue(desktop),
        meteredProvider.overrideWithValue(AsyncData(metered)),
        torrentPlayerProvider.overrideWithValue(player),
        torrentFilesProvider.overrideWithValue(const NoTorrentFiles()),
        ownTorrentsProvider.overrideWithValue(ownTorrents ?? MemoryTorrents()),
        imageCacheCleanerProvider.overrideWithValue(clearImages ?? () async {}),
        iconFilterProvider.overrideWithValue(const KeepIcons()),
        imageLoaderProvider.overrideWithValue(images ?? (_) => testImage),
        if (opener != null) linkOpenerProvider.overrideWithValue(opener),
        ...overrides,
      ],
      child: const ReleaseSearchApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, String label) async {
  // На телефоні в меню коротка назва.
  final short = HomeTab.values
      .where((tab) => tab.label == label)
      .firstOrNull
      ?.shortLabel;
  final full = find.text(label);
  final item = full.evaluate().isEmpty && short != null
      ? find.text(short)
      : full;
  // На телефоні боком бічне меню прокручується.
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

Future<void> search(WidgetTester tester, String title) async {
  if (find.byType(TextField).evaluate().isEmpty) {
    await openTab(tester, 'Пошук');
  }
  // На телевізорі поле приймає текст лише після натискання.
  await tester.tap(find.byType(TextField));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), title);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}
