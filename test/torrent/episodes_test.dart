import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/torrent/episodes.dart';
import 'package:toloka_client/torrent/torrent_player.dart';

const _mb = 1000 * 1000;

/// Номер файлу — його місце в [paths].
List<TorrentVideo> videos(List<String> paths, {Map<String, int>? sizes}) => [
  for (final (index, path) in paths.indexed)
    (
      index: index,
      name: path.split('/').last,
      path: path,
      size: (sizes?[path] ?? 1000) * _mb,
    ),
];

void main() {
  String? after(List<TorrentVideo> files, String path) =>
      nextEpisode(files, files.singleWhere((v) => v.path == path))?.path;

  test('йде за номером, а не за порядком у торенті чи абеткою', () {
    final files = videos(['Серія 10.mkv', 'Серія 2.mkv', 'Серія 9.mkv']);
    expect(after(files, 'Серія 2.mkv'), 'Серія 9.mkv');
    expect(after(files, 'Серія 9.mkv'), 'Серія 10.mkv');
    expect(after(files, 'Серія 10.mkv'), isNull);
  });

  test('регістр і нулі попереду не міняють порядку', () {
    final files = videos([
      'show.s01e03.mkv',
      'Show.S01E2.mkv',
      'SHOW.s1e01.mkv',
    ]);
    expect(after(files, 'SHOW.s1e01.mkv'), 'Show.S01E2.mkv');
    expect(after(files, 'Show.S01E2.mkv'), 'show.s01e03.mkv');
  });

  test('після останньої серії сезону йде наступна папка', () {
    final files = videos([
      'Шоу/Сезон 1/01.mkv',
      'Шоу/Сезон 2/01.mkv',
      'Шоу/Сезон 1/02.mkv',
      'Шоу/Сезон 2/02.mkv',
    ]);
    expect(after(files, 'Шоу/Сезон 1/01.mkv'), 'Шоу/Сезон 1/02.mkv');
    expect(after(files, 'Шоу/Сезон 1/02.mkv'), 'Шоу/Сезон 2/01.mkv');
  });

  test('семпли, заставки й доповнення пропускає', () {
    final files = videos(
      [
        'S/S01E01.mkv',
        'S/S01E01.sample.mkv',
        'S/S01E02.mkv',
        'S/S01E03.mkv',
        'S/Zakadr/Extras/About.mkv',
      ],
      sizes: {'S/S01E01.sample.mkv': 30},
    );
    expect(after(files, 'S/S01E01.mkv'), 'S/S01E02.mkv');
    expect(after(files, 'S/S01E03.mkv'), isNull);
    expect(after(files, 'S/S01E01.sample.mkv'), isNull);
  });

  test('підпис показує номери, якщо вони є в назві', () {
    expect(episodeLabel('Show.S01E02.1080p.mkv'), 'Сезон 1, серія 2');
    expect(episodeLabel('show_s2_e010.mkv'), 'Сезон 2, серія 10');
    expect(episodeLabel('Серія 2.mkv'), 'Серія 2.mkv');
  });

  test('з копій Internet Archive лишається одна', () {
    List<String> kept(List<String> paths, [Map<String, int>? sizes]) => [
      for (final v in withoutCopies(videos(paths, sizes: sizes))) v.path,
    ];
    expect(
      kept(['a.mpeg', 'a.mp4', 'a_512kb.mp4', 'a.ogv'], {'a.mpeg': 3000}),
      ['a.mp4'],
    );
    expect(kept(['a.avi', 'a_512kb.mp4'], {'a.avi': 3000}), ['a.avi']);
    expect(kept(['a.mp4', 'a.ia.mp4'], {'a.mp4': 3000}), ['a.mp4']);
    expect(kept(['частина 1.mp4', 'частина 2.mp4']), hasLength(2));
  });
}
