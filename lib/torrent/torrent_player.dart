import 'package:flutter/services.dart';

import 'torrent_data.dart';

/// [path] — шлях усередині торента: у папках сезонів назви файлів повторюються.
typedef TorrentFile = ({int index, String name, String path, int size});
typedef TorrentVideo = TorrentFile;

/// [progress] — частка файлу на диску, від 0 до 1. Якщо [chunked], файл
/// завеликий: качається частинами, а переглянуте видаляється.
/// [ahead] — скільки байтів після позиції плеєра вже завантажено.
/// [tracker] — чому трекер востаннє не дав учасників; null — усе гаразд.
typedef TorrentStats = ({
  int downloadRate,
  int peers,
  double progress,
  bool chunked,
  int ahead,
  String? error,
  String? tracker,
});

/// Виклик рушія; відомі збої — [PlatformException] з кодом.
typedef EngineCall = Future<Object?> Function(
  String method, [
  Map<String, Object?> arguments,
]);

Future<Object?> _androidEngine(
  String method, [
  Map<String, Object?> arguments = const {},
]) =>
    const MethodChannel('toloka_client/torrent')
        .invokeMethod<Object?>(method, arguments);

/// Нативний рушій libtorrent (TorrentStreamer.kt). Одночасно один торент.
class TorrentPlayer {
  /// [call] — на Android канал до застосунку, на комп'ютері окремий процес.
  const TorrentPlayer([this._call = _androidEngine]);

  final EngineCall _call;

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

  Future<List<TorrentFile>> _files(
    String method, [
    Map<String, Object?> arguments = const {},
  ]) async {
    final files = (await _call(method, arguments))! as List;
    return [
      for (final f in files.cast<Map>())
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
  /// Разом із ним качаються файли [subtitles]. Файл, більший за [limit]
  /// байтів, качається частинами; null — типова межа рушія.
  Future<Uri> stream(
    int fileIndex, {
    List<int> subtitles = const [],
    int? limit,
  }) async => Uri.parse(
    (await _call('stream', {
          'index': fileIndex,
          'subtitles': subtitles,
          'limit': ?limit,
        }))!
        as String,
  );

  /// Вміст файлу субтитрів, переданого в [stream]; null — ще качається.
  Future<Uint8List?> subtitle(int fileIndex) async =>
      await _call('subtitle', {'index': fileIndex}) as Uint8List?;

  Future<TorrentStats> stats() async {
    final s = (await _call('stats'))! as Map;
    return (
      downloadRate: s['downloadRate'] as int,
      peers: s['peers'] as int,
      progress: (s['progress'] as num).toDouble(),
      chunked: s['chunked'] as bool,
      ahead: s['ahead'] as int,
      error: s['error'] as String?,
      tracker: s['tracker'] as String?,
    );
  }

  /// Зупиняє обмін і видаляє завантажене.
  Future<void> close() => _call('close');

  /// Видаляє останнє відео, яке лишається на диску після перегляду.
  Future<void> clearCache() => _call('clearCache');
}
