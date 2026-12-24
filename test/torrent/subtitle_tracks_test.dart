import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/storage/subtitle_settings.dart';
import 'package:toloka_client/torrent/subtitle_tracks.dart';

import '../ui/fake_subtitles.dart';

void main() {
  test('назви доріжок зрозумілі й без повторів', () {
    final options = parseSubtitleTracks(
      jsonEncode([
        {'type': 'audio', 'id': 1, 'lang': 'ukr'},
        subtitleTrack(1, lang: 'ukr', title: 'Forced', forced: true),
        subtitleTrack(2, lang: 'uk-UA', title: 'українська'),
        subtitleTrack(3, lang: 'eng', title: 'SDH', selected: true),
        subtitleTrack(4, lang: 'pol', forced: true),
        subtitleTrack(5),
        subtitleTrack(6, lang: 'tlh'),
      ]),
    );
    expect(options.options.map((o) => o.label), [
      'Українська · Forced',
      'Українська',
      'Англійська · SDH',
      'Польська · форсовані',
      'Доріжка 5',
      'tlh',
    ]);
    expect(options.selected, '3');
    expect(parseSubtitleTracks('').options, isEmpty);
  });

  test('добір доріжки: мова обов’язкова, далі вид і назва', () {
    const options = [
      SubtitleOption(id: '1', language: 'ukr', title: 'Forced'),
      SubtitleOption(id: '2', language: 'ukr', title: 'Netflix'),
      SubtitleOption(id: '3', language: 'ukr', title: 'Толока'),
      SubtitleOption(id: '4', language: 'eng'),
      SubtitleOption(id: '5'),
    ];
    String? match(SubtitleChoice choice) => matchSubtitles(options, choice)?.id;
    expect(match(const SubtitleChoice(language: 'uk')), '2');
    expect(match(const SubtitleChoice(language: 'uk', title: 'Толока')), '3');
    expect(match(const SubtitleChoice(language: 'uk', forced: true)), '1');
    expect(match(const SubtitleChoice(language: 'en', forced: true)), '4');
    expect(match(const SubtitleChoice()), '5');
    expect(match(const SubtitleChoice(language: 'fr')), isNull);
  });

  test('минулий вибір відновлюється один раз', () async {
    final engine = FakeSubtitleEngine([
      subtitleTrack(1, lang: 'eng', selected: true),
      subtitleTrack(2, lang: 'ukr'),
    ]);
    final subtitles = PlayerSubtitles(engine);
    addTearDown(subtitles.dispose);
    const settings = SubtitleSettings(choice: SubtitleChoice(language: 'uk'));
    await subtitles.refresh(settings);
    expect(engine.selected, '2');
    await subtitles.select(subtitles.options.first);
    await subtitles.refresh(settings);
    expect(engine.selected, '1');
  });

  test(
    'у наступній серії вибір відновлюється знову, а затримка своя',
    () async {
      final engine = FakeSubtitleEngine([
        subtitleTrack(1, lang: 'eng', selected: true),
        subtitleTrack(2, lang: 'ukr'),
      ]);
      final saved = <Duration>[];
      final subtitles = PlayerSubtitles(engine, onDelayChanged: saved.add);
      addTearDown(subtitles.dispose);
      const settings = SubtitleSettings(choice: SubtitleChoice(language: 'uk'));
      await subtitles.refresh(settings);
      await subtitles.setDelay(const Duration(seconds: 2));
      await engine.select('1');

      await subtitles.restart(Duration.zero);
      expect(subtitles.options, isEmpty);
      expect(engine.properties['sub-delay'], '0.0');
      expect(saved, [const Duration(seconds: 2)]);
      await subtitles.refresh(settings);
      expect(engine.selected, '2');
    },
  );

  test('вимкнені субтитри лишаються вимкненими в наступному файлі', () async {
    final engine = FakeSubtitleEngine([
      subtitleTrack(1, lang: 'ukr', selected: true),
    ]);
    final subtitles = PlayerSubtitles(engine);
    addTearDown(subtitles.dispose);
    await subtitles.refresh(const SubtitleSettings().withChoice(null));
    expect(engine.selected, isNull);
    expect(subtitles.selected, isNull);
  });

  test('без вибору діє доріжка, яку визначив файл', () async {
    final engine = FakeSubtitleEngine([
      subtitleTrack(1, lang: 'eng'),
      subtitleTrack(2, lang: 'pol', selected: true),
    ]);
    final subtitles = PlayerSubtitles(engine);
    addTearDown(subtitles.dispose);
    await subtitles.refresh(const SubtitleSettings());
    expect(subtitles.selected?.id, '2');
  });

  test('mpv малює лише субтитри-зображення', () async {
    final engine = FakeSubtitleEngine([
      subtitleTrack(1, lang: 'ukr', selected: true),
      subtitleTrack(2, lang: 'ukr', codec: 'hdmv_pgs_subtitle'),
    ]);
    final subtitles = PlayerSubtitles(engine);
    addTearDown(subtitles.dispose);
    await subtitles.refresh(const SubtitleSettings());
    expect(engine.properties['sub-visibility'], 'no');
    await subtitles.select(subtitles.options.last);
    expect(engine.properties['sub-visibility'], 'yes');
    await subtitles.select(null);
    expect(engine.properties['sub-visibility'], 'no');
  });

  test('затримка обмежена й передається в секундах', () async {
    final engine = FakeSubtitleEngine([]);
    final saved = <Duration>[];
    final subtitles = PlayerSubtitles(engine, onDelayChanged: saved.add);
    addTearDown(subtitles.dispose);
    await subtitles.setDelay(const Duration(milliseconds: -1100));
    expect(engine.properties['sub-delay'], '-1.1');
    await subtitles.setDelay(const Duration(minutes: 5));
    expect(engine.properties['sub-delay'], '60.0');
    expect(saved, [
      const Duration(milliseconds: -1100),
      PlayerSubtitles.maxDelay,
    ]);
  });
}
