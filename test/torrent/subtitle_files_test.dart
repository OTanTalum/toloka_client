import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/storage/subtitle_settings.dart';
import 'package:toloka_client/torrent/subtitle_files.dart';
import 'package:toloka_client/torrent/subtitle_tracks.dart';
import 'package:toloka_client/torrent/torrent_player.dart';

import '../ui/fake_subtitles.dart';

var _next = 0;
TorrentFile file(String path, {int size = 100}) =>
    (index: _next++, name: path.split('/').last, path: path, size: size);
TorrentVideo video(String path) => file(path, size: 1000000000);

List<String> found(
  TorrentVideo v,
  List<TorrentVideo> all,
  List<String> subs,
) => [
  for (final f in subtitlesFor(v, all, [for (final s in subs) file(s)])) f.path,
];

void main() {
  test('субтитри серії: за назвою, номером або папкою', () {
    final first = video('Show/Show.S01E01.1080p.WEB.mkv');
    final second = video('Show/Show.S01E02.1080p.WEB.mkv');
    final tenth = video('Show/Show.S01E10.1080p.WEB.mkv');
    final all = [first, second, tenth];
    const subs = [
      'Show/Show.S01E01.1080p.WEB.eng.srt',
      'Show/Show.S01E01.1080p.WEB.ukr.srt',
      'Show/Subs/show s01e01 forced.srt',
      'Show/Subs/Show.S01E02.1080p.WEB/2_English.srt',
      'Show/Subs/Show.S01E10.srt',
      'Show/readme.srt',
    ];
    expect(found(first, all, subs), [
      'Show/Show.S01E01.1080p.WEB.ukr.srt',
      'Show/Show.S01E01.1080p.WEB.eng.srt',
      'Show/Subs/show s01e01 forced.srt',
    ]);
    expect(found(second, all, subs), [
      'Show/Subs/Show.S01E02.1080p.WEB/2_English.srt',
    ]);
    expect(found(tenth, all, subs), ['Show/Subs/Show.S01E10.srt']);
  });

  test('назва без кодека в дужках і схожі номери', () {
    final fifth = video('[Grp] Аніме - 5 [1080p].mkv');
    final fiftieth = video('[Grp] Аніме - 50 [1080p].mkv');
    const subs = ['Аніме - 5.ass', 'Аніме - 50.ukr.ass'];
    expect(found(fifth, [fifth, fiftieth], subs), ['Аніме - 5.ass']);
    expect(found(fiftieth, [fifth, fiftieth], subs), ['Аніме - 50.ukr.ass']);
  });

  test('однакові назви серій розрізняє папка сезону', () {
    final one = video('Серіал/Сезон 1/01.mkv');
    final two = video('Серіал/Сезон 2/01.mkv');
    const subs = ['Серіал/Сезон 1/Subs/01.srt', 'Серіал/Сезон 2/01.srt'];
    expect(found(one, [one, two], subs), [subs[0]]);
    expect(found(two, [one, two], subs), [subs[1]]);
  });

  test('до єдиного фільму підходять усі субтитри', () {
    final movie = video('Film (2020)/Film.2020.mkv');
    final sample = file('Film (2020)/Sample/sample.mkv', size: 1000);
    expect(found(movie, [movie, sample], ['Film (2020)/Фільм укр.srt']), [
      'Film (2020)/Фільм укр.srt',
    ]);
  });

  test('мова й назва доріжки беруться зі шляху', () {
    final v = video('Show/Show.S01E01.mkv');
    ({String? language, String? title}) read(String path) =>
        describeSubtitles(file(path), v);
    expect(read('Show/Show.S01E01.ukr.forced.srt'), (
      language: 'uk',
      title: 'forced',
    ));
    expect(read('Show/Show.S01E01.en.SDH.srt'), (language: 'en', title: 'SDH'));
    expect(read('Show/Subs/Ukrainian/DniproFilm/Show.S01E01.srt'), (
      language: 'uk',
      title: 'DniproFilm',
    ));
    expect(read('Show/Subs/Show.S01E01/2_English.srt'), (
      language: 'en',
      title: null,
    ));
    expect(read('Show/Show.S01E01.srt'), (language: null, title: null));
  });

  test('кодування визначається за вмістом', () {
    const ukrainian = 'Привіт, їжаче!';
    expect(
      decodeSubtitles(Uint8List.fromList(utf8.encode('\uFEFF$ukrainian'))),
      ukrainian,
    );
    expect(
      decodeSubtitles(
        Uint8List.fromList([
          0xFF, 0xFE, //
          for (final c in ukrainian.codeUnits) ...[c & 0xFF, c >> 8],
        ]),
      ),
      ukrainian,
    );
    // «Привіт» у Windows-1251, «zażółć» у 1250, «déjà» у 1252.
    expect(
      decodeSubtitles(Uint8List.fromList([0xCF, 0xF0, 0xE8, 0xE2, 0xB3, 0xF2])),
      'Привіт',
    );
    expect(
      decodeSubtitles(
        Uint8List.fromList([0x7A, 0x61, 0xBF, 0xF3, 0xB3, 0xE6]),
        language: 'pl',
      ),
      'zażółć',
    );
    expect(
      decodeSubtitles(Uint8List.fromList([0x64, 0xE9, 0x6A, 0xE0])),
      'déjà',
    );
  });

  test('мову без позначки видно з літер', () {
    final v = video('a.mkv');
    String? language(String name, String text) => readSubtitles(
      file(name),
      v,
      Uint8List.fromList(utf8.encode(text)),
    ).language;
    expect(language('a.srt', 'Їхній дім'), 'uk');
    expect(language('a.srt', 'Это мы'), 'ru');
    expect(language('a.srt', 'Hello'), isNull);
    expect(language('a.ice.srt', 'Їхній дім'), 'uk');
  });

  group('у плеєрі', () {
    const ukrainian = SubtitleFile(text: '', language: 'uk');

    test('файл не вмикається сам, але відновлює минулий вибір', () async {
      for (final remembered in [false, true]) {
        final engine = FakeSubtitleEngine([
          subtitleTrack(1, lang: 'eng', selected: true),
        ]);
        final subtitles = PlayerSubtitles(engine);
        addTearDown(subtitles.dispose);
        await subtitles.refresh(
          SubtitleSettings(
            choice: remembered ? const SubtitleChoice(language: 'uk') : null,
          ),
        );
        await subtitles.addFiles([ukrainian, const SubtitleFile(text: '')]);
        expect(subtitles.options.map((o) => o.label), [
          'Англійська',
          'Українська · файл',
          'Файл субтитрів',
        ]);
        expect(engine.selected, remembered ? '2' : '1');
        expect(subtitles.selected?.id, engine.selected);
      }
    });

    test('ручний вибір і вимкнення файл не змінює', () async {
      final engine = FakeSubtitleEngine([subtitleTrack(1, lang: 'eng')]);
      final subtitles = PlayerSubtitles(engine);
      addTearDown(subtitles.dispose);
      await subtitles.refresh(
        const SubtitleSettings(choice: SubtitleChoice(language: 'uk')),
      );
      await subtitles.select(subtitles.options.single);
      await subtitles.addFiles([ukrainian]);
      expect(engine.selected, '1');

      final off = FakeSubtitleEngine([]);
      final disabled = PlayerSubtitles(off);
      addTearDown(disabled.dispose);
      await disabled.refresh(const SubtitleSettings().withChoice(null));
      await disabled.addFiles([ukrainian]);
      expect(off.selected, isNull);
    });

    test('вибраний файл має перевагу над вбудованою доріжкою', () {
      const options = [
        SubtitleOption(id: '1', language: 'ukr'),
        SubtitleOption(id: '2', language: 'uk', external: true),
      ];
      expect(matchSubtitles(options, options.last.choice)?.id, '2');
      expect(matchSubtitles(options, options.first.choice)?.id, '1');
    });
  });
}
