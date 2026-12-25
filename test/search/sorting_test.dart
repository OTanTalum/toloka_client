import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/sorting.dart';
import 'package:toloka_client/search/title_group.dart';

Release release(String title, {int? year, int? seeders, DateTime? added}) =>
    Release(
      id: '$title$year$seeders',
      source: 'a',
      title: title,
      sourceUrl: Uri.https('a.test'),
      year: year,
      seeders: seeders,
      addedOn: added,
    );

void main() {
  final groups = [
    ...groupReleases([release('Unknown')]),
    ...groupReleases([
      release('Old', year: 1984, seeders: 5, added: DateTime(2026, 12, 20)),
      release('Old', year: 1984, seeders: 6, added: DateTime(2020)),
    ]),
    ...groupReleases([
      release('New', year: 2026, seeders: 10, added: DateTime(2026, 12, 1)),
    ]),
    ...groupReleases([
      release('Same', year: 2026, seeders: 10, added: DateTime(2026, 12, 1)),
    ]),
  ];
  List<String> sorted(SortOrder order) => [
    for (final group in sortGroups(groups, order)) group.releases.first.title,
  ];

  test('порядок результатів, невідоме в кінці, рівні не міняються', () {
    expect(sorted(SortOrder.quality), ['Unknown', 'Old', 'New', 'Same']);
    expect(sorted(SortOrder.newest), ['New', 'Same', 'Old', 'Unknown']);
    expect(sorted(SortOrder.added), ['Old', 'New', 'Same', 'Unknown']);
    // Роздавачі всіх роздач фільму додаються: 5 + 6 > 10.
    expect(sorted(SortOrder.popular), ['Old', 'New', 'Same', 'Unknown']);
  });

  test('роки з межами й без', () {
    expect(anyYears.contains(null), isTrue);
    expect((from: 2010, to: null).contains(null), isFalse);
    expect((from: 2010, to: null).contains(2010), isTrue);
    expect((from: null, to: 2010).contains(2011), isFalse);
    expect((from: 2010, to: 2012).contains(2011), isTrue);
  });
}
