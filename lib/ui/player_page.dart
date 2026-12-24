import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../search/models.dart';
import '../search/title_group.dart';
import '../sources/release_source.dart';
import '../storage/library_store.dart';
import '../torrent/subtitle_tracks.dart';
import '../torrent/torrent_player.dart';
import 'device.dart';
import 'formatting.dart';
import 'library_state.dart';
import 'player_controls.dart';
import 'providers.dart';
import 'subtitle_state.dart';
import 'tv_player_controls.dart';

/// Перегляд торента під час завантаження.
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({
    super.key,
    required this.group,
    required this.release,
    this.fileName,
  });

  final TitleGroup group;
  final Release release;

  /// Файл, з якого продовжити перегляд; null — вибирає користувач.
  final String? fileName;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  static const _bufferBytes = 96 * 1024 * 1024;
  static const _backBufferBytes = 48 * 1024 * 1024;

  static const _savePeriod = 10;

  /// Коротший перегляд — випадковий запуск, його не запам'ятовуємо.
  static const _minWatched = Duration(seconds: 10);

  late final TorrentPlayer _torrent;
  late final LibraryNotifier _library;
  TorrentVideo? _file;
  int _polls = 0;
  Player? _player;
  VideoController? _video;
  PlayerSubtitles? _subtitles;
  StreamSubscription<Tracks>? _tracks;
  Timer? _statsTimer;
  StreamSubscription<String>? _errors;

  List<TorrentVideo>? _choices;
  TorrentStats? _stats;
  String _message = 'Отримуємо торент…';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    // dispose уже не може звертатися до ref.
    _torrent = ref.read(torrentPlayerProvider);
    _library = ref.read(libraryProvider.notifier);
    _start();
  }

  @override
  void dispose() {
    _statsTimer?.cancel();
    // Стан не можна змінювати, поки дерево віджетів розбирається.
    if (_entry() case final entry?) {
      Future.microtask(() => _library.saveEntry(entry));
    }
    _errors?.cancel();
    _tracks?.cancel();
    _subtitles?.dispose();
    _player?.dispose();
    _torrent.close();
    super.dispose();
  }

  Future<void> _start() => _guard(() async {
    final data = await ref.read(torrentLoaderProvider)(widget.release);
    if (!mounted) return;
    setState(() => _message = 'Читаємо список файлів…');
    final videos = await _torrent.open(data);
    if (!mounted) return;
    if (videos.length == 1) return _play(videos.single);
    if (videos.where((v) => v.name == widget.fileName).firstOrNull
        case final file?) {
      return _play(file);
    }
    videos.sort((a, b) => a.name.compareTo(b.name));
    setState(() => _choices = videos);
  });

  Future<void> _play(TorrentVideo file) => _guard(() async {
    setState(() {
      _choices = null;
      _message = 'Шукаємо учасників роздачі…';
    });
    final url = await _torrent.stream(file.index);
    final library = await ref.read(libraryProvider.future);
    final store = ref.read(libraryStoreProvider);
    final subtitleDelay = await store.subtitleDelay(widget.release, file.name);
    if (!mounted) return;
    _file = file;
    final player = _player = Player(
      configuration: const PlayerConfiguration(bufferSize: _bufferBytes),
    );
    final video = VideoController(player);
    _errors = player.stream.error.listen((message) {
      debugPrint('Player: $message');
      // Помилки окремих доріжок не зупиняють уже запущене відео.
      if (player.state.duration == Duration.zero) {
        _fail('Плеєр не зміг відкрити файл');
      }
    });
    if (player.platform case final NativePlayer native) {
      await native.setProperty('alang', 'ukr,uk');
      // Файл і так на диску, друга копія лише навантажувала б пам'ять.
      await native.setProperty('cache-on-disk', 'no');
      await native.setProperty('demuxer-max-back-bytes', '$_backBufferBytes');
      // Після паузи на буферизацію набрати запас, щоб не смикалося.
      await native.setProperty('cache-pause-wait', '2');
      // Рідкісна роздача може довго віддавати потрібну частину.
      await native.setProperty('network-timeout', '600');
      final subtitles = _subtitles = PlayerSubtitles(
        MpvSubtitleEngine(player, native),
        onDelayChanged: (delay) =>
            store.saveSubtitleDelay(widget.release, file.name, delay),
      );
      await _showSubtitles(subtitles, subtitleDelay);
    }
    await player.open(
      Media('$url', start: library.positionOf(widget.release, file.name)),
    );
    if (!mounted) return;
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    setState(() => _video = video);
  });

  Future<void> _showSubtitles(PlayerSubtitles subtitles, Duration delay) async {
    var settings = await ref.read(subtitleSettingsProvider.future);
    if (!mounted) return;
    ref.listenManual(subtitleSettingsProvider, (_, next) {
      if (next.value case final value?) {
        settings = value;
        subtitles.applyStyle(value);
      }
    });
    _tracks = _player!.stream.tracks.listen((_) => subtitles.refresh(settings));
    await subtitles.applyStyle(settings);
    if (delay != Duration.zero && mounted) await subtitles.setDelay(delay);
  }

  WatchEntry? _entry() {
    final file = _file;
    final state = _player?.state;
    if (file == null || state == null || state.position < _minWatched) {
      return null;
    }
    return WatchEntry(
      group: widget.group,
      release: widget.release,
      fileName: file.name,
      position: state.position,
      duration: state.duration,
      watchedAt: DateTime.now(),
    );
  }

  Future<void> _poll() async {
    if (++_polls % _savePeriod == 0) {
      if (_entry() case final entry?) unawaited(_library.saveEntry(entry));
    }
    final stats = await _torrent.stats();
    if (!mounted) return;
    setState(() => _stats = stats);
    if (stats.error != null) _fail(_torrentError(stats.error!));
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on SourceException catch (e) {
      _fail('Не вдалося отримати торент: ${statusText(e.status)}');
    } on PlatformException catch (e) {
      final details = e.details;
      _fail(
        e.code == 'no_space' && details is Map
            ? 'Недостатньо місця: потрібно '
                  '${formatSize(details['needed'] as int)}, '
                  'вільно ${formatSize(details['free'] as int)}. '
                  'Звільніть пам’ять.'
            : _torrentError(e.code),
      );
    }
  }

  String _torrentError(String code) => switch (code) {
    'no_metadata' => 'Не знайдено учасників роздачі за magnet-посиланням',
    'no_video' => 'У торенті немає відеофайлів',
    'no_space' => 'Недостатньо вільного місця на пристрої',
    _ => 'Помилка торент-рушія',
  };

  void _fail(String message) {
    if (!mounted) return;
    _statsTimer?.cancel();
    _player?.stop();
    setState(() {
      _failed = true;
      _video = null;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final stats = _stats;
    final subtitles = _subtitles;
    if (video != null && subtitles != null && ref.watch(isTvProvider)) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: TvPlayerControls(
          video: video,
          subtitles: subtitles,
          title: widget.group.name,
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.group.name, overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: video == null || subtitles == null
                  ? _waiting()
                  : PlayerControls(
                      video: video,
                      subtitles: subtitles,
                      title: widget.group.name,
                    ),
            ),
            if (video != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_statsText(stats)),
              ),
          ],
        ),
      ),
    );
  }

  String _statsText(TorrentStats? stats) {
    if (stats == null) return 'Шукаємо учасників роздачі…';
    // Округлення вниз, щоб 100% означало справді повний файл.
    final percent = stats.chunked
        ? 'Частинами · попереду ${formatSize(stats.ahead)}'
        : 'Завантажено ${(stats.progress * 100).floor()}%';
    if (stats.progress >= 1) return percent;
    if (stats.peers == 0) return '$percent · шукаємо учасників роздачі…';
    return '$percent · учасників: ${stats.peers} · '
        '${formatSize(stats.downloadRate)}/с';
  }

  Widget _waiting() {
    final choices = _choices;
    if (choices != null) {
      return ListView(
        children: [
          for (final file in choices)
            ListTile(
              autofocus: file == choices.first,
              leading: const Icon(Icons.play_circle_outline),
              title: Text(file.name),
              subtitle: Text(formatSize(file.size)),
              onTap: () => _play(file),
            ),
        ],
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            if (_failed)
              const Icon(Icons.error_outline, size: 40)
            else
              const CircularProgressIndicator(),
            Text(_message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
