import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/matching.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/ranking.dart';

Release release({
  String id = '1',
  String title = 'Дюна / Dune',
  int? year = 2021,
  Seasons? seasons,
  Quality? quality,
  Ukrainian? ukrainian,
  int? seeders,
  DateTime? addedOn,
}) => Release(
  id: id,
  source: 's',
  title: title,
  year: year,
  seasons: seasons,
  quality: quality,
  ukrainian: ukrainian,
  seeders: seeders,
  addedOn: addedOn,
  sourceUrl: Uri.parse('https://example.com'),
);

void main() {
  group('назва', () {
    test('збігається за словами, початком останнього слова й роком', () {
      for (final q in ['дюна', 'DUNE', 'дюн', 'дюна 2021']) {
        expect(matchesTitle(release(), q), isTrue, reason: q);
      }
      for (final q in ['', ' / ', 'юна', 'дюна 1984', 'дюн dune']) {
        expect(matchesTitle(release(), q), isFalse, reason: q);
      }
    });

    test('варіанти апострофа рівнозначні', () {
      expect(matchesTitle(release(title: 'Пам’ять'), "пам'ять"), isTrue);
    });
  });

  group('фільтр дати', () {
    // Вибір у календарі дає локальний час; має значення лише календарна дата.
    final query = SearchQuery(
      title: 'дюна',
      addedFrom: DateTime(2026, 12, 10, 23, 59),
    );

    test('включає початкову дату й відкидає попередній день', () {
      expect(
        passesFilters(release(addedOn: DateTime.utc(2026, 12, 10)), query),
        isTrue,
      );
      expect(
        passesFilters(release(addedOn: DateTime.utc(2026, 12, 9)), query),
        isFalse,
      );
    });

    test('невідома дата проходить лише без фільтра', () {
      expect(passesFilters(release(), query), isFalse);
      expect(passesFilters(release(), SearchQuery(title: 'дюна')), isTrue);
    });
  });

  test('фільтри року, сезону, якості та звуку', () {
    final r = release(
      seasons: (first: 1, last: 3),
      quality: Quality.uhd4k,
      ukrainian: Ukrainian.dub,
    );
    bool ok(SearchQuery q) => passesFilters(r, q);
    expect(
      ok(SearchQuery(title: '', years: (from: 2021, to: 2021), season: 2)),
      isTrue,
    );
    expect(ok(SearchQuery(title: '', years: (from: 1984, to: 1984))), isFalse);
    expect(ok(SearchQuery(title: '', season: 4)), isFalse);
    expect(ok(SearchQuery(title: '', qualities: {Quality.sd})), isFalse);
    final ukrainian = SearchQuery(title: '', ukrainianAudio: true);
    expect(ok(ukrainian), isTrue);
    expect(
      passesFilters(release(ukrainian: Ukrainian.subtitles), ukrainian),
      isFalse,
    );
  });

  test(
    'порядок: український звук, якість, роздавачі, дата; невідоме в кінці',
    () {
      final list = [
        release(id: 'none'),
        release(
          id: 'hd-old',
          quality: Quality.hd720,
          seeders: 5,
          addedOn: DateTime.utc(2025),
        ),
        release(id: 'hd-no-date', quality: Quality.hd720, seeders: 5),
        release(
          id: 'hd-new',
          quality: Quality.hd720,
          seeders: 5,
          addedOn: DateTime.utc(2026),
        ),
        release(id: 'hd-popular', quality: Quality.hd720, seeders: 9),
        release(id: '4k', quality: Quality.uhd4k),
        release(id: 'sd-dub', quality: Quality.sd, ukrainian: Ukrainian.dub),
      ]..sort(compareReleases);
      expect(list.map((r) => r.id), [
        'sd-dub',
        '4k',
        'hd-popular',
        'hd-new',
        'hd-old',
        'hd-no-date',
        'none',
      ]);
    },
  );
}
