import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_parser.dart';

// Приклади з tests/test_release.py проєкту toloka-mcp.
void main() {
  test('український звук і субтитри', () {
    const cases = {
      'Пі / Pi (1998) BDRip 1080p Eng, sub Ukr/Eng': Ukrainian.subtitles,
      'Фонтан (2006) 4K Eng Sub Ukr': Ukrainian.subtitles,
      'Фонтан (2006) 4K Ukr': Ukrainian.audio,
      '2xUkr/Eng': Ukrainian.audio,
      'Фонтан (2006) 720p Ukr Dub': Ukrainian.dub,
      'The Fountain (2006) BDRemux 1080p Ukr (Dub)': Ukrainian.dub,
      'Фонтан, дубляж українською': Ukrainian.dub,
      'Фільм укр. | субтитри англ': Ukrainian.audio,
      'Фонтан (2006) 4K Eng': null,
    };
    cases.forEach((title, expected) {
      expect(parseUkrainian(title), expected, reason: title);
    });
  });

  test('якість', () {
    const cases = {
      'X 2160p': Quality.uhd4k,
      'X UHD BDRemux': Quality.uhd4k,
      'X UHD-BDRip 1080p H.265': Quality.fullHd1080,
      'X 1080p': Quality.fullHd1080,
      'X 720p': Quality.hd720,
      'X DVDRip': Quality.sd,
      'X BDRip': null,
    };
    cases.forEach((title, expected) {
      expect(parseQuality(title), expected, reason: title);
    });
  });

  test('рік у дужках важливіший за число в назві', () {
    expect(parseYear('Blade Runner 2049 (2017) 2160p'), 2017);
    expect(parseYear('The Fountain 2006 2160p'), 2006);
    expect(parseYear('Фільм 1080p'), isNull);
  });

  test('сезони', () {
    expect(parseSeasons('А S02E04'), (first: 2, last: 2));
    expect(parseSeasons('А (Сезон 1) 2019'), (first: 1, last: 1));
    expect(parseSeasons('А Сезони 3-5'), (first: 3, last: 5));
    expect(parseSeasons('А / Season 2'), (first: 2, last: 2));
    expect(parseSeasons('А. 2 сезон'), (first: 2, last: 2));
    expect(parseSeasons('А 1-3 сезони'), (first: 1, last: 3));
    expect(parseSeasons('Фонтан (2006)'), isNull);
  });

  test('серіал упізнається за словами й номерами серій', () {
    for (final title in [
      'Тіні (міні-серіал) / Shadows (2025) 1080p',
      'Shadows S01E03 1080p',
      'Shadows S02 2160p',
      'Тіні [8 з 10] (2025)',
      'Тіні. Серії 1-4 (2025)',
      'Тіні (Сезон 1) (2025)',
    ]) {
      final release = describeRelease(
        id: '1',
        source: 'x',
        title: title,
        sourceUrl: Uri.https('a.test'),
      );
      expect(release.kind, TitleKind.series, reason: title);
    }
    for (final title in [
      'Дюна / Dune (2021) 1080p',
      'E.T. (1982) BDRip',
      'Один з нас (2020) 1080p',
      'World Series (2020)',
    ]) {
      expect(parseKind(title), isNull, reason: title);
    }
  });

  test('«1080р» з українською літерою — теж якість', () {
    expect(parseQuality('Дюна (2021) WEB-DL 1080р'), Quality.fullHd1080);
    expect(parseNames('Дюна 1080р Ukr'), ['Дюна']);
  });
}
