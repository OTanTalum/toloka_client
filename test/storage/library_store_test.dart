import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/storage/database.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/storage/release_json.dart';

final release = describeRelease(
  id: '1',
  source: 'utp',
  title: 'Чорнобиль (Сезон 1) / Chernobyl (2019) 1080p Ukr Dub',
  sourceUrl: Uri.parse('https://example.com/1'),
  sizeBytes: 5,
  seeders: 2,
  addedOn: DateTime.utc(2026, 4, 26),
  previewUrl: Uri.parse('https://example.com/p.jpg'),
  torrentUrl: Uri.parse('https://example.com/1?passkey=secret'),
  titleId: 'utp:2.7',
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
}
