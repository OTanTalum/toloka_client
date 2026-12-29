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
      'Jaguar AKA Le jaguar 1996 1080p WEB-DL': ['Jaguar', 'Le jaguar'],
      'AKA (2023) 1080p': ['AKA'],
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

  test('сезони й серії одного серіалу — одна група', () {
    final [show, film] = groupReleases([
      release('1', 'Тіні (Сезон 1) / Shadows (Season 1) (2019) 1080p'),
      release('2', 'Shadows S03E05 2023 1080p', source: 'b'),
      release('3', 'Тіні. 2 сезон (2021) 720p'),
      release('4', 'Тіні / Shadows (Сезони 1-3) (2019-2023) 1080p'),
      release('5', 'Тіні. Серії 1-4 (2024)'),
      release('film', 'Тіні / Shadows (1999) 1080p'),
    ]);
    expect({for (final r in show.releases) r.id}, {'1', '2', '3', '4', '5'});
    expect(film.releases.single.id, 'film');
    expect(show.year, 2019);
    expect(show.seasons, (first: 1, last: 3));
    expect(show.seasonNumbers, [1, 2, 3]);
    expect({for (final r in show.releasesOf(2)) r.id}, {'3', '4'});
  });

  test('інша назва після AKA збирає роздачі разом', () {
    final group = groupReleases([
      release('1', 'Jaguar AKA Le jaguar 1996 1080p WEB-DL'),
      release('2', 'Ягуар / Le Jaguar (1996) 1080p', source: 'b'),
    ]).single;
    expect(group.names, ['Ягуар', 'Le Jaguar']);
  });

  test('різні назви об’єднує номер, і нова відповідь сайту їх не розділяє', () {
    final jaguar = release('1', 'Jaguar 1996 1080p', titleId: 'x:7');
    final yahuar = release('2', 'Ягуар (1996) 1080p', source: 'b');
    final other = release('3', 'Дюна (1996) 1080p', source: 'b');
    final merged = mergeTitles(
      groupReleases([jaguar, other, yahuar]),
      (g) => g.name == 'Дюна' ? 'film:2' : 'film:1',
    );
    expect(
      [
        for (final g in merged) {for (final r in g.releases) r.id},
      ],
      [
        {'1', '2'},
        {'3'},
      ],
    );
    expect(merged.first.name, 'Ягуар');
    // Сторінка фільму додає свіжі роздачі до вже відомих.
    final again = groupReleases([
      ...merged.first.releases,
      jaguar,
      yahuar,
      release('4', 'Ягуар (1996) 720p', source: 'b'),
    ]);
    expect(again.single.releases, hasLength(3));
  });

  test('різним номерам самого сайту віримо більше', () {
    final groups = groupReleases([
      release('1', 'Jaguar 1996 1080p', titleId: 'x:7'),
      release('2', 'Ягуар (1996) 1080p', titleId: 'x:8'),
    ]);
    expect(mergeTitles(groups, (_) => 'film:1'), hasLength(2));
    expect(mergeTitles(groups, (_) => null), hasLength(2));
  });

  test('серіали з однією назвою, але різними номерами не зливаються', () {
    expect(
      ids([
        release('1', 'Shogun S01 (1980)', titleId: 'x:1'),
        release('2', 'Shogun S01 (2024)', titleId: 'x:2'),
        release('3', 'Shogun S01 (2024) 1080p'),
      ]),
      [
        {'1'},
        {'2', '3'},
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

  test('по одній роздачі на кожну якість, від найвищої', () {
    final all = [
      release('unknown', 'X (2021) Ukr', seeders: 5),
      release('dead', 'X (2021) 1080p Ukr', seeders: 0),
      release('hd', 'X (2021) 1080p Ukr', seeders: 9),
      release('uhd', 'X (2021) 2160p Ukr', seeders: 0),
    ];
    expect(bestOfEachQuality(all).map((r) => r.id), ['uhd', 'hd', 'unknown']);
    expect(bestOfEachQuality(const []), isEmpty);
  });
}
