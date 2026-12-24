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
