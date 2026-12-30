import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/page_cache.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/storage/database.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/storage/release_json.dart';
import 'package:toloka_client/storage/subtitle_settings.dart';

final release = describeRelease(
  id: '1',
  source: 'demo',
  title: 'Чорнобиль (Сезон 1) / Chernobyl (2019) 1080p Ukr Dub',
  sourceUrl: Uri.parse('https://example.com/1'),
  sizeBytes: 5,
  seeders: 2,
  addedOn: DateTime.utc(2026, 4, 26),
  previewUrl: Uri.parse('https://example.com/p.jpg'),
  torrentUrl: Uri.parse('https://example.com/1?passkey=secret'),
  titleId: 'demo:2.7',
);

void main() {
  late AppDatabase db;
  late LibraryStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LibraryStore(db);
  });
  tearDown(() => db.close());

  test('JSON зберігає поля, але не адресу з ключем трекера', () {
    final json = releaseToJson(release);
    expect('$json', isNot(contains('passkey')));
    final copy = releaseFromJson(json);
    expect(releaseToJson(copy), json);
    expect(copy.seasons, (first: 1, last: 1));
    expect(copy.quality, Quality.fullHd1080);
    expect(copy.ukrainian, Ukrainian.dub);
    expect(copy.addedOn, release.addedOn);
    expect(copy.torrentUrl, isNull);
  });

  test('обране додається та прибирається', () async {
    final [group] = groupReleases([release]);
    await store.addFavorite(group);
    await store.addFavorite(group);
    expect((await store.favorites()).single.name, 'Чорнобиль');
    await store.removeFavorite(group);
    expect(await store.favorites(), isEmpty);
  });

  test('позиція оновлюється окремо для кожного файлу', () async {
    final [group] = groupReleases([release]);
    WatchEntry entry(String file, int minute, int day) => WatchEntry(
      group: group,
      release: group.releases.single,
      fileName: file,
      position: Duration(minutes: minute),
      duration: const Duration(minutes: 60),
      watchedAt: DateTime(2026, 12, day),
    );
    await store.saveEntry(entry('e1', 5, 1));
    await store.saveEntry(entry('e2', 59, 2));
    await store.saveEntry(entry('e1', 30, 3));
    final [first, second] = await store.history();
    expect((first.fileName, first.progress), ('e1', 0.5));
    expect(first.isFinished, isFalse);
    expect(second.isFinished, isTrue);
  });

  test('налаштування субтитрів зберігаються повністю', () async {
    expect((await store.subtitleSettings()).hasDefaultLook, isTrue);
    const settings = SubtitleSettings(
      size: SubtitleSize.huge,
      color: SubtitleColor.gray,
      background: SubtitleBackground.black,
      height: SubtitleHeight.high,
      choice: SubtitleChoice(language: 'uk', title: 'Студія', forced: true),
    );
    await store.saveSubtitleSettings(settings);
    expect((await store.subtitleSettings()).toJson(), settings.toJson());
  });

  test('невідомі значення налаштувань замінюються типовими', () {
    final settings = SubtitleSettings.fromJson({'size': 'x', 'color': 5});
    expect(settings.hasDefaultLook, isTrue);
    expect(settings.off, isFalse);
  });

  test('затримка субтитрів належить одному файлу', () async {
    const delay = Duration(milliseconds: -1500);
    await store.saveSubtitleDelay(release, 'e1', delay);
    await store.saveSubtitleDelay(release, 'e2', delay);
    expect(await store.subtitleDelay(release, 'e1'), delay);
    expect(await store.subtitleDelay(release, 'e3'), Duration.zero);
    await store.saveSubtitleDelay(release, 'e1', Duration.zero);
    expect(await store.subtitleDelay(release, 'e1'), Duration.zero);
    // Очищення історії прибирає й назви файлів, але не вигляд.
    const settings = SubtitleSettings(size: SubtitleSize.large);
    await store.saveSubtitleSettings(settings);
    await store.clearHistory();
    expect(await store.subtitleDelay(release, 'e2'), Duration.zero);
    expect((await store.subtitleSettings()).size, SubtitleSize.large);
  });

  test('база другої версії отримує таблицю налаштувань', () async {
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) => raw.execute('PRAGMA user_version = 2'),
      ),
    );
    addTearDown(old.close);
    expect((await LibraryStore(old).subtitleSettings()).off, isFalse);
  });

  test('сторінка пошуку зберігає адресу торента лише без ключа', () async {
    PageKey key(String title, [String? cursor]) =>
        (source: 's', title: title, addedFrom: null, cursor: cursor);
    Release from(String url) => Release(
      id: url,
      source: 's',
      title: 'A',
      sourceUrl: Uri.https('a.test'),
      torrentUrl: Uri.parse(url),
    );
    const open = 'https://example.org/download.php?id=777';
    await store.save(
      key('100%'),
      SourcePage([
        from(open),
        from('https://a.test/1?passkey=secret'),
        from('magnet:?xt=urn:btih:a&tr=secret'),
      ], nextCursor: '50'),
    );
    await store.save(key('100% так'), const SourcePage([]));
    final saved = (await store.load(key('100%')))!.page;
    expect(saved.nextCursor, '50');
    expect(
      [for (final r in saved.releases) r.torrentUrl?.toString()],
      [open, null, null],
    );
    await store.forget('100%');
    expect(await store.load(key('100%')), isNull);
    expect(await store.load(key('100% так')), isNotNull);
  });

  test('пошкоджений запис не ламає список', () async {
    await db
        .into(db.favorites)
        .insert(
          FavoritesCompanion.insert(
            key: 'x',
            data: '[{"id": 1}]',
            addedAt: DateTime(2026),
          ),
        );
    expect(await store.favorites(), isEmpty);
  });

  test('прибирає лише те, чого вже не прочитає', () async {
    final now = DateTime.now();
    DateTime daysAgo(int days) => now.subtract(Duration(days: days));
    for (final (key, days) in [('new', 89), ('old', 91)]) {
      await db
          .into(db.artworks)
          .insert(
            ArtworksCompanion.insert(
              key: key,
              tmdb: true,
              checkedAt: daysAgo(days),
            ),
          );
    }
    for (final (id, days) in [
      ('available:film:1', 13),
      ('available:film:2', 15),
      ('latest', 15),
    ]) {
      await db
          .into(db.cachedLists)
          .insert(
            CachedListsCompanion.insert(
              id: id,
              data: '[]',
              fetchedAt: daysAgo(days),
            ),
          );
    }
    final [group] = groupReleases([release]);
    for (var i = 0; i < LibraryStore.historyLimit + 5; i++) {
      await store.saveEntry(
        WatchEntry(
          group: group,
          release: release,
          fileName: '$i.mkv',
          position: const Duration(minutes: 1),
          duration: const Duration(minutes: 40),
          watchedAt: now.subtract(Duration(hours: i)),
        ),
      );
    }

    final history = await store.history();
    await store.prune();
    expect(
      [for (final a in await db.select(db.artworks).get()) a.key],
      ['new'],
    );
    expect(
      {for (final list in await db.select(db.cachedLists).get()) list.id},
      {'available:film:1', 'latest'},
    );
    final left = await db.select(db.watchPositions).get();
    expect(left, hasLength(LibraryStore.historyLimit));
    expect(
      [for (final entry in await store.history()) entry.fileName],
      [for (final entry in history) entry.fileName],
    );
  });
}
