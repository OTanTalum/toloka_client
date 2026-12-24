import 'package:flutter/services.dart';

import 'torrent_data.dart';

/// [path] — шлях усередині торента: у папках сезонів назви файлів повторюються.
typedef TorrentFile = ({int index, String name, String path, int size});
typedef TorrentVideo = TorrentFile;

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
  /// [title] видно у сповіщенні, коли завантаження триває у фоні.
  Future<List<TorrentVideo>> open(TorrentData data, {required String title}) =>
      _files('open', {
        'title': title,
        if (data is TorrentFileData)
          'torrent': data.bytes
        else
          'magnet': '${data.magnet}',
      });

  /// Окремі файли текстових субтитрів відкритого торента.
  Future<List<TorrentFile>> subtitles() => _files('subtitles');

  Future<List<TorrentFile>> _files(String method, [Object? arguments]) async {
    final files = await _channel.invokeListMethod<Map>(method, arguments);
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
  /// Разом із ним качаються файли [subtitles].
  Future<Uri> stream(int fileIndex, {List<int> subtitles = const []}) async =>
      Uri.parse(
        (await _channel.invokeMethod<String>('stream', {
          'index': fileIndex,
          'subtitles': subtitles,
        }))!,
      );

  /// Вміст файлу субтитрів, переданого в [stream]; null — ще качається.
  Future<Uint8List?> subtitle(int fileIndex) =>
      _channel.invokeMethod<Uint8List>('subtitle', {'index': fileIndex});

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
