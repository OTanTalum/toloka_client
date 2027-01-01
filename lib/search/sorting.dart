import 'models.dart';
import 'title_group.dart';

/// Впорядковує знайдене на трекерах. Невідоме значення — в кінці, рівні
/// лишаються в порядку пошуку, тобто за якістю.
/// [rating] — оцінка з каталогу, трекери її не знають.
List<TitleGroup> sortGroups(
  List<TitleGroup> groups,
  SortOrder order, {
  double? Function(TitleGroup group)? rating,
}) {
  final List<num> Function(TitleGroup)? keys = switch (order) {
    SortOrder.newest => (g) => [_year(g), _added(g)],
    SortOrder.added => (g) => [_added(g)],
    SortOrder.popular => (g) => [_seeders(g)],
    SortOrder.rating => (g) => [rating?.call(g) ?? -1],
    // Оцінки IMDb приходять окремо, за ними впорядковує екран пошуку.
    SortOrder.match || SortOrder.quality || SortOrder.imdb => null,
  };
  return keys == null ? groups : sortByKeys(groups, keys);
}

/// Впорядковує фільми каталогу. Ті, що не мають роздач, стоять у кінці,
/// якщо порядок залежить від роздач.
List<T> sortMatches<T>(
  List<T> matches,
  SortOrder order, {
  required TitleGroup? Function(T match) group,
  required int? Function(T match) year,
  required double? Function(T match) rating,
}) {
  List<num> Function(T) of(List<num> Function(TitleGroup) keys, int count) =>
      (m) => switch (group(m)) {
        final found? => keys(found),
        null => List.filled(count, -2),
      };
  final List<num> Function(T)? keys = switch (order) {
    SortOrder.match || SortOrder.imdb => null,
    SortOrder.newest => (m) => [
      // Новий сезон серіалу каталог роком не позначає.
      _max([year(m), if (group(m) case final found?) _year(found)]),
    ],
    SortOrder.rating => (m) => [rating(m) ?? -1],
    SortOrder.added => of((g) => [_added(g)], 1),
    SortOrder.popular => of((g) => [_seeders(g)], 1),
    SortOrder.quality => of(
      (g) => [g.ukrainian?.index ?? -1, g.quality?.index ?? -1],
      2,
    ),
  };
  return keys == null ? matches : sortByKeys(matches, keys);
}

/// Від більшого до меншого; рівні лишаються в попередньому порядку.
List<T> sortByKeys<T>(List<T> items, List<num> Function(T item) keys) {
  final rows = [
    for (final (index, item) in items.indexed)
      (index: index, item: item, keys: keys(item)),
  ];
  rows.sort((a, b) {
    for (final (i, key) in a.keys.indexed) {
      final order = b.keys[i].compareTo(key);
      if (order != 0) return order;
    }
    return a.index.compareTo(b.index);
  });
  return [for (final row in rows) row.item];
}

/// Рік найновішого сезону, а не першого показу.
int _year(TitleGroup group) => _max(group.releases.map((r) => r.year));

int _added(TitleGroup group) =>
    _max(group.releases.map((r) => r.addedOn?.millisecondsSinceEpoch));

/// Скільки людей роздають фільм у всіх роздачах разом.
int _seeders(TitleGroup group) =>
    group.releases.fold(-1, (sum, r) => sum + (r.seeders ?? 0));

int _max(Iterable<int?> values) =>
    values.nonNulls.fold(-1, (max, v) => v > max ? v : max);
