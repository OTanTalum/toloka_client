import 'dart:typed_data';

import 'subtitle_files.dart';
import 'torrent_data.dart';
import 'torrent_player.dart';

/// Торент одного перегляду: який файл грає, які субтитри ще качаються
/// і чи варто запускати рушій знову після збою. Про плеєр не знає.
class FilmStream {
  FilmStream(this._engine, {required this.title, this._now = DateTime.now});

  /// Якщо рушій зупинився знову так скоро, повтори вже не допоможуть.
  static const recoveryPause = Duration(minutes: 1);

  /// Чий торент зараз відкрито в рушії: він один на весь застосунок.
  static final _owners = Expando<FilmStream>();

  final TorrentPlayer _engine;
  final String title;
  final DateTime Function() _now;

  late TorrentData _data;
  List<TorrentVideo> _videos = const [];
  TorrentVideo? _file;

  /// Файли субтитрів до цього відео, які ще качаються.
  List<TorrentFile> _subtitles = const [];
  bool _readingSubtitles = false;
  DateTime? _recovered;

  List<TorrentVideo> get videos => _videos;
  bool get waitsForSubtitles => _subtitles.isNotEmpty;

  Future<List<TorrentVideo>> open(TorrentData data) async {
    _owners[_engine] = this;
    _data = data;
    _file = null;
    _subtitles = const [];
    return _videos = await _engine.open(data, title: title);
  }

  /// Адреса [file] для плеєра. Рушій віддає лише один файл після відкриття,
  /// тому для наступного (чи того самого після збою) торент відкривається знову.
  Future<Uri> start(TorrentVideo file, {int? limit}) async {
    if (_file != null) await open(_data);
    _file = file;
    final subtitles = subtitlesFor(file, _videos, await _engine.subtitles());
    final url = await _engine.stream(
      file.index,
      subtitles: [for (final s in subtitles) s.index],
      limit: limit,
    );
    _subtitles = subtitles;
    return url;
  }

  Future<TorrentStats> stats() => _engine.stats();

  /// Чи варто після збою рушія запустити той самий файл ще раз.
  bool mayRecover() {
    final now = _now();
    final last = _recovered;
    if (last != null && now.difference(last) < recoveryPause) return false;
    _recovered = now;
    return true;
  }

  /// Субтитри, які докачалися після попереднього виклику.
  Future<List<SubtitleFile>> readySubtitles() async {
    final video = _file;
    final waiting = _subtitles;
    if (_readingSubtitles || video == null || waiting.isEmpty) return const [];
    _readingSubtitles = true;
    try {
      final contents = <TorrentFile, Uint8List>{};
      for (final file in waiting) {
        if (await _engine.subtitle(file.index) case final bytes?) {
          contents[file] = bytes;
        }
      }
      // Тим часом могла ввімкнутися наступна серія.
      if (!identical(waiting, _subtitles)) return const [];
      _subtitles = [
        for (final file in waiting)
          if (!contents.containsKey(file)) file,
      ];
      return [
        for (final MapEntry(key: file, value: bytes) in contents.entries)
          readSubtitles(file, video, bytes),
      ];
    } finally {
      _readingSubtitles = false;
    }
  }

  /// Сторінка плеєра закривається вже після появи наступної, тож рушій може
  /// вже відкривати інший фільм. Тоді зупиняти нема чого.
  Future<void> close() async {
    final owner = _owners[_engine];
    if (owner != null && owner != this) return;
    await _engine.close();
  }
}
