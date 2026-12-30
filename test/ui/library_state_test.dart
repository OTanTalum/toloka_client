import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/storage/library_store.dart';
import 'package:toloka_client/ui/library/library_state.dart';
import 'package:toloka_client/ui/providers.dart';

import 'pump_app.dart';

/// Рахує, скільки разів історію прочитано з бази.
class _CountingStore extends LibraryStore {
  _CountingStore(super.db);

  int reads = 0;

  @override
  Future<List<WatchEntry>> history() {
    reads++;
    return super.history();
  }
}

WatchEntry _entry(String film, int minute, {String file = 'film.mkv'}) {
  final release = describeRelease(
    id: film,
    source: 'demo',
    title: '$film (2021) 1080p',
    sourceUrl: Uri.parse('https://example.com/$film'),
  );
  return WatchEntry(
    group: groupReleases([release]).single,
    release: release,
    fileName: file,
    position: Duration(minutes: minute),
    duration: const Duration(minutes: 100),
    watchedAt: DateTime(2026, 1, 1, 0, minute),
  );
}

List<(String, String, int)> _describe(Iterable<WatchEntry> history) => [
  for (final e in history) (e.release.id, e.fileName, e.position.inMinutes),
];

void main() {
  late _CountingStore store;
  late ProviderContainer container;

  setUp(() {
    final db = memoryDatabase();
    store = _CountingStore(db);
    container = ProviderContainer(
      overrides: [libraryStoreProvider.overrideWithValue(store)],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    container.listen(libraryProvider, (_, _) {});
  });

  LibraryNotifier library() => container.read(libraryProvider.notifier);
  Future<LibraryState> state() => container.read(libraryProvider.future);

  test('збереження місця не перечитує історію', () async {
    await library().saveEntry(_entry('Дюна', 1));
    await library().saveEntry(_entry('Вонка', 2));
    await library().saveEntry(_entry('Дюна', 3, file: 'extra.mkv'));
    await library().saveEntry(_entry('Дюна', 4));
    expect(store.reads, 1);
    final shown = _describe((await state()).history);
    expect(shown, [
      ('Дюна', 'film.mkv', 4),
      ('Дюна', 'extra.mkv', 3),
      ('Вонка', 'film.mkv', 2),
    ]);
    // У базі те саме, що й на екрані.
    expect(_describe(await store.history()), shown);
  });

  test('місце, збережене під час перечитування, не губиться', () async {
    await state();
    await Future.wait([
      library().saveQuery('дюна'),
      library().saveEntry(_entry('Дюна', 1)),
      library().toggleFavorite(_entry('Вонка', 1).group),
      library().saveEntry(_entry('Дюна', 2)),
    ]);
    final now = await state();
    expect(_describe(now.history), [('Дюна', 'film.mkv', 2)]);
    expect(now.queries, ['дюна']);
    expect(now.favorites, hasLength(1));
  });

  test('історія на екрані не довша за збережену', () async {
    var state = const LibraryState();
    for (var i = 0; i < LibraryStore.historyLimit + 5; i++) {
      state = state.withEntry(_entry('Фільм $i', 1));
    }
    expect(state.history, hasLength(LibraryStore.historyLimit));
    expect(state.history.first.release.id, 'Фільм 104');
  });
}
