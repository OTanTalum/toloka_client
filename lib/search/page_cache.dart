import '../sources/release_source.dart';

/// Усе, що джерело враховує у запиті. Решта фільтрів діє вже на пристрої.
typedef PageKey = ({
  String source,
  String title,
  DateTime? addedFrom,
  String? cursor,
});

typedef SavedPage = ({SourcePage page, DateTime loadedAt});

/// Сторінки видачі, які вже надіслав сайт.
abstract interface class PageCache {
  Future<SavedPage?> load(PageKey key);
  Future<void> save(PageKey key, SourcePage page);

  /// Забуває всі сторінки цього запиту.
  Future<void> forget(String title);
}

class MemoryPageCache implements PageCache {
  final _pages = <PageKey, SavedPage>{};

  @override
  Future<SavedPage?> load(PageKey key) async => _pages[key];

  @override
  Future<void> save(PageKey key, SourcePage page) async =>
      _pages[key] = (page: page, loadedAt: DateTime.now());

  @override
  Future<void> forget(String title) async =>
      _pages.removeWhere((key, _) => key.title == title);
}
