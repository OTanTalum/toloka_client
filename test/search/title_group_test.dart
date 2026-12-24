import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';

Release release(
  String id,
  String title, {
  String source = 'a',
  String? titleId,
  int? seeders,
  int? size,
}) => describeRelease(
  id: id,
  source: source,
  title: title,
  sourceUrl: Uri.https('example.com', id),
  titleId: titleId,
  seeders: seeders,
  sizeBytes: size,
);

List<Set<String>> ids(List<Release> releases) => [
  for (final g in groupReleases(releases)) {for (final r in g.releases) r.id},
];

void main() {
  test('назви без року, сезону та якості', () {
    const cases = {
      'Дюна / Dune (2021) BDRip 1080p Ukr/Eng': ['Дюна', 'Dune'],
      'Той, що біжить по лезу 2049 / Blade Runner 2049 (2017) 2160p': [
        'Той, що біжить по лезу 2049',
        'Blade Runner 2049',
      ],
      'Чорнобиль (Сезон 1) / Chernobyl (Season 1) (2019) 1080p': [
        'Чорнобиль',
        'Chernobyl',
      ],
      'Dune.2021.1080p.BluRay': ['Dune'],
      'The Fountain 2006 BDRip Ukr': ['The Fountain'],
      '1917 (2019) 1080p': ['1917'],
      'Severance S02E04 1080p': ['Severance'],
      'Тіні забутих предків': ['Тіні забутих предків'],
    };
    cases.forEach((title, names) => expect(parseNames(title), names));
  });

  test('одна назва й рік — один фільм, ремейк окремо', () {
    expect(
      ids([
        release('1', 'Дюна / Dune (2021) 2160p'),
        release('2', 'Dune 2021 1080p', source: 'b'),
        release('3', 'Дюна / Dune (1984) DVDRip'),
        release('4', 'Дюна (2021) 720p'),
      ]),
      [
        {'1', '2', '4'},
        {'3'},
      ],
    );
  });

  test('роздача без року не приєднується за назвою', () {
    expect(
      ids([release('1', 'Дюна (2021)'), release('2', 'Дюна 1080p')]),
      hasLength(2),
    );
  });

  test('номер фільму важливіший за назву', () {
    expect(
      ids([
        release('1', 'Дюна (2021)', titleId: 'x:1'),
        release('2', 'Dune Extended (2022)', titleId: 'x:1'),
        release('3', 'Дюна (2021)', titleId: 'x:2'),
        // Два фільми мають цю назву й рік, тож вибрати не можна.
        release('4', 'Дюна (2021)'),
      ]),
      [
        {'1', '2'},
        {'3'},
        {'4'},
      ],
    );
  });

  test('повтор тієї самої роздачі замінює стару', () {
    final [group] = groupReleases([
      release('1', 'Дюна (2021)', seeders: 1),
      release('1', 'Дюна (2021)', seeders: 9),
    ]);
    expect(group.releases.single.seeders, 9);
  });

  test('для перегляду важливі роздавачі, звук, якість і мережа', () {
    final dead = release('dead', 'X (2021) 2160p Ukr', seeders: 0);
    final uhd = release('uhd', 'X (2021) 2160p Ukr', seeders: 5);
    final big = release('big', 'X (2021) 1080p Ukr', seeders: 90, size: 20);
    final small = release('small', 'X (2021) 1080p Ukr', seeders: 9, size: 8);
    final english = release('eng', 'X (2021) 2160p Eng', seeders: 99);
    final all = [english, dead, big, small, uhd];
    expect(bestForWatching(all, metered: false)!.id, 'uhd');
    expect(bestForWatching(all, metered: true)!.id, 'small');
    expect(bestForWatching([dead], metered: false)!.id, 'dead');
    expect(bestForWatching([], metered: false), isNull);
  });
}
