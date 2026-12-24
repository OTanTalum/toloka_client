import 'package:flutter/services.dart';

import 'torrent_data.dart';

/// [path] — шлях усередині торента: у папках сезонів назви файлів повторюються.
typedef TorrentVideo = ({int index, String name, String path, int size});

/// [progress] — частка файлу на диску, від 0 до 1. Якщо [chunked], файл
/// не вміщується: качається частинами, а переглянуте видаляється.
/// [ahead] — скільки байтів після позиції плеєра вже завантажено.
typedef TorrentStats = ({
  int downloadRate,
  int peers,
  double progress,
  bool chunked,
  int ahead,
  String? error,
});

/// Нативний рушій libtorrent (TorrentStreamer.kt). Одночасно один торент.
class TorrentPlayer {
  const TorrentPlayer();

  static const _channel = MethodChannel('toloka_client/torrent');

  /// Повертає відеофайли торента, а попередній закриває. Для magnet спершу шукає метадані в мережі.
  Future<List<TorrentVideo>> open(TorrentData data) async {
    final files = await _channel.invokeListMethod<Map>('open', {
      if (data is TorrentFileData)
        'torrent': data.bytes
      else
        'magnet': '${data.magnet}',
    });
    return [
      for (final f in files!)
        (
          index: f['index'] as int,
          name: f['name'] as String,
          path: f['path'] as String,
          size: f['size'] as int,
        ),
    ];
  }

  /// Локальна адреса, з якої плеєр читає файл під час завантаження.
  /// Після одного [open] можна ввімкнути лише один файл.
  Future<Uri> stream(int fileIndex) async => Uri.parse(
    (await _channel.invokeMethod<String>('stream', {'index': fileIndex}))!,
  );

  Future<TorrentStats> stats() async {
    final s = (await _channel.invokeMapMethod<String, Object?>('stats'))!;
    return (
      downloadRate: s['downloadRate'] as int,
      peers: s['peers'] as int,
      progress: s['progress'] as double,
      chunked: s['chunked'] as bool,
      ahead: s['ahead'] as int,
      error: s['error'] as String?,
    );
  }

  /// Зупиняє обмін і видаляє завантажене.
  Future<void> close() => _channel.invokeMethod('close');
}
