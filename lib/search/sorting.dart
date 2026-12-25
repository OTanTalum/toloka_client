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
    SortOrder.quality => null,
  };
  if (keys == null) return groups;
  final rows = [
    for (final (index, group) in groups.indexed)
      (index: index, group: group, keys: keys(group)),
  ];
  rows.sort((a, b) {
    for (final (i, key) in a.keys.indexed) {
      final order = b.keys[i].compareTo(key);
      if (order != 0) return order;
    }
    return a.index.compareTo(b.index);
  });
  return [for (final row in rows) row.group];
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
