import 'torrent_player.dart';

/// Папки з доповненнями, які не є серіями.
final _extras = RegExp(
  r'(?:^|/)[^/]*(?:sample|extras?|featurettes?|bonus|trailers?|бонус|'
  r'додатк|трейлер)[^/]*/',
  caseSensitive: false,
);
final _parts = RegExp(r'\d+|\D+');
final _seasonEpisode = RegExp(
  r'(?<![a-zа-яіїєґ\d])s(\d{1,2})[ ._-]*e(\d{1,3})(?!\d)',
  caseSensitive: false,
);

/// Порядок за шляхом, де «Серія 2» стоїть перед «Серія 10».
int compareEpisodes(TorrentVideo a, TorrentVideo b) {
  final left = _split(a.path);
  final right = _split(b.path);
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = BigInt.tryParse(left[i]);
    final y = BigInt.tryParse(right[i]);
    final order = x != null && y != null
        ? x.compareTo(y)
        : left[i].compareTo(right[i]);
    if (order != 0) return order;
  }
  return left.length.compareTo(right.length);
}

List<String> _split(String path) => [
  for (final part in _parts.allMatches(path.toLowerCase())) part[0]!,
];

/// Серія, яка йде в торенті після [current]. null — це остання серія.
TorrentVideo? nextEpisode(List<TorrentVideo> videos, TorrentVideo current) {
  final episodes = mainVideos(videos)..sort(compareEpisodes);
  final at = episodes.indexWhere((v) => v.index == current.index);
  return at < 0 ? null : episodes.elementAtOrNull(at + 1);
}

/// Фільм або серії без семплів і доповнень.
List<TorrentVideo> mainVideos(List<TorrentVideo> videos) {
  final sizes = [for (final v in videos) v.size]..sort();
  // Семпли й заставки значно менші за звичайну серію.
  final minSize = sizes[sizes.length ~/ 2] ~/ 4;
  return [
    for (final v in videos)
      if (v.size >= minSize && !_extras.hasMatch(v.path)) v,
  ];
}

/// «Сезон 1, серія 2», а якщо номерів у назві немає — сама назва файлу.
String episodeLabel(String fileName) {
  final match = _seasonEpisode.firstMatch(fileName);
  return match == null
      ? fileName
      : 'Сезон ${int.parse(match[1]!)}, серія ${int.parse(match[2]!)}';
}

final _videoCopy = RegExp(
  r'(?:_512kb|_edit|\.ia|\.hd)?\.[^./]+$',
  caseSensitive: false,
);
final _mp4 = RegExp(r'(?<!_512kb)\.(?:mp4|m4v)$', caseSensitive: false);

/// Internet Archive кладе поруч із фільмом його ж копії в інших форматах:
/// «film.mpeg», «film.mp4», «film_512kb.mp4», «film.ogv». Лишає по одному
/// файлу: MP4 звичайної якості, а без нього найбільший.
List<TorrentVideo> withoutCopies(List<TorrentVideo> videos) {
  final best = <String, TorrentVideo>{};
  for (final video in videos) {
    final film = video.path.replaceFirst(_videoCopy, '').toLowerCase();
    final other = best[film];
    if (other == null || _isBetterCopy(video, other)) best[film] = video;
  }
  return best.values.toList();
}

bool _isBetterCopy(TorrentVideo a, TorrentVideo b) {
  final (x, y) = (_mp4.hasMatch(a.path), _mp4.hasMatch(b.path));
  return x == y ? a.size > b.size : x;
}
