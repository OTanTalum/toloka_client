import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../log.dart';
import '../search/models.dart';
import '../search/title_group.dart';
import '../search/title_parser.dart';
import '../sources/release_source.dart';
import '../storage/library_store.dart';
import '../torrent/episodes.dart';
import '../torrent/subtitle_files.dart';
import '../torrent/subtitle_tracks.dart';
import '../torrent/torrent_data.dart';
import '../torrent/torrent_player.dart';
import 'desktop_player_controls.dart';
import 'device.dart';
import 'focus_cue.dart';
import 'formatting.dart';
import 'library_state.dart';
import 'next_episode.dart';
import 'player_controls.dart';
import 'providers.dart';
import 'subtitle_state.dart';
import 'theme.dart';
import 'tv_player_controls.dart';
import 'tv_video.dart';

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
  late final NextEpisode _next = NextEpisode(onPlay: _playNext);
  late TorrentData _data;
  List<TorrentVideo> _videos = const [];
  TorrentVideo? _file;

  /// Файли субтитрів до цього відео, які ще качаються.
  List<TorrentFile> _subtitleFiles = const [];
  bool _addingSubtitles = false;

  /// Попередню серію закрито, а наступну ще не відкрито.
  bool _switching = false;
  int _polls = 0;
  Duration? _savedPosition;
  Player? _player;
  VideoController? _controller;
  late final bool _tv = ref.read(isTvProvider);

  /// Вивід відео на телевізорі, де [_controller] не потрібен.
  TvVideo? _tvVideo;

  /// Відео відкрито, його можна показувати.
  bool _ready = false;
  PlayerSubtitles? _subtitles;
  StreamSubscription<Tracks>? _tracks;
  Timer? _statsTimer;
  StreamSubscription<String>? _errors;
  StreamSubscription<Duration>? _positions;
  StreamSubscription<bool>? _completed;

  List<TorrentVideo>? _choices;
  late final _status = ValueNotifier(_statusText(null));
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
    _positions?.cancel();
    _completed?.cancel();
    _tracks?.cancel();
    _next.dispose();
    _status.dispose();
    _subtitles?.dispose();
    if (_tvVideo case final video?) {
      video.dispose().whenComplete(() => _player?.dispose());
    } else {
      _player?.dispose();
    }
    _torrent.close();
    super.dispose();
  }

  late final bool _desktop = ref.read(isDesktopProvider);

  /// На комп'ютері згорнуте вікно грає далі.
  bool get _inBackground =>
      !_desktop &&
      switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.hidden ||
        AppLifecycleState.paused ||
        AppLifecycleState.detached => true,
        _ => false,
      };

  Future<void> _start() => _guard(() async {
    final data = await ref.read(torrentLoaderProvider)(widget.release);
    if (!mounted) return;
    _data = data;
    setState(() => _message = 'Читаємо список файлів…');
    final videos = _videos = await _torrent.open(
      data,
      title: widget.group.name,
    );
    if (!mounted) return;
    if (videos.length == 1) return _play(videos.single);
    if (videos.where((v) => v.name == widget.fileName).firstOrNull
        case final file?) {
      return _play(file);
    }
    videos.sort(compareEpisodes);
    setState(() => _choices = videos);
  });

  Future<void> _play(TorrentVideo file) => _guard(() {
    setState(() {
      _choices = null;
      _message = 'Шукаємо учасників роздачі…';
    });
    return _load(file);
  });

  /// Плеєр лишається той самий, тому повноекранний режим, швидкість і вибрані
  /// доріжки зберігаються.
  Future<void> _playNext(TorrentVideo file) => _guard(() async {
    if (_entry(finished: true) case final entry?) {
      unawaited(_library.saveEntry(entry));
    }
    _statsTimer?.cancel();
    _subtitleFiles = const [];
    _switching = true;
    _status.value = _statusText(null);
    await _player!.stop();
    if (!mounted) return;
    await _torrent.open(_data, title: widget.group.name);
    if (!mounted) return;
    await _load(file);
  });

  Future<void> _load(TorrentVideo file) async {
    final subtitleFiles = subtitlesFor(
      file,
      _videos,
      await _torrent.subtitles(),
    );
    final url = await _torrent.stream(
      file.index,
      subtitles: [for (final s in subtitleFiles) s.index],
    );
    final library = await ref.read(libraryProvider.future);
    final store = ref.read(libraryStoreProvider);
    final subtitleDelay = await store.subtitleDelay(widget.release, file.name);
    if (!mounted) return;
    _file = file;
    _savedPosition = null;
    final player = _player ?? await _createPlayer();
    await _subtitles?.restart(subtitleDelay);
    if (!mounted) return;
    _subtitleFiles = subtitleFiles;
    _subtitles?.loading = subtitleFiles.isNotEmpty;
    _switching = false;
    await player.open(
      Media(
        '$url',
        start: library.positionOf(widget.release, file.name) ?? Duration.zero,
      ),
      // Застосунок могли згорнути, поки торент відкривався.
      play: !_inBackground,
    );
    if (!mounted) return;
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    setState(() => _ready = true);
    if (player.state.duration == Duration.zero) {
      await player.stream.duration.firstWhere(
        (d) => d > Duration.zero,
        orElse: () => Duration.zero,
      );
    }
    if (mounted) _next.prepare(_after(file));
  }

  /// Кілька файлів фільму — це частини або доповнення, їх не чіпаємо.
  TorrentVideo? _after(TorrentVideo file) =>
      widget.group.kind == TitleKind.series ||
          parseKind(file.name) == TitleKind.series
      ? nextEpisode(_videos, file)
      : null;

  Future<Player> _createPlayer() async {
    final player = _player = Player(
      configuration: const PlayerConfiguration(bufferSize: _bufferBytes),
    );
    if (!_tv) {
      _controller = VideoController(
        player,
        // На Linux звичайне «auto» пробує й непридатні декодери, а їхні помилки
        // не відрізнити від пошкодженого файлу.
        configuration: VideoControllerConfiguration(
          hwdec: Platform.isLinux ? 'auto-safe' : null,
        ),
      );
    }
    _errors = player.stream.error.listen((message) {
      appLog.add('Плеєр', message);
      // Помилки окремих доріжок не зупиняють уже запущене відео.
      if (!_switching && player.state.duration == Duration.zero) {
        _fail('Плеєр не зміг відкрити файл');
      }
    });
    void updateNext() => _next.update(
      player.state.position,
      player.state.duration,
      player.state.rate,
    );
    _positions = player.stream.position.listen((_) => updateNext());
    _completed = player.stream.completed.listen((completed) {
      if (!completed) return;
      updateNext();
      _next.finish();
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
      if (_tv) {
        final video = _tvVideo = TvVideo(MpvVideoEngine(player, native));
        await video.start();
      }
      final store = ref.read(libraryStoreProvider);
      final subtitles = _subtitles = PlayerSubtitles(
        MpvSubtitleEngine(player, native),
        onDelayChanged: (delay) =>
            store.saveSubtitleDelay(widget.release, _file!.name, delay),
      );
      if (_tvVideo case final video?) {
        subtitles.addListener(
          () => video.drawsSubtitles = subtitles.selected?.drawnByMpv ?? false,
        );
      }
      await _showSubtitles(subtitles);
    }
    return player;
  }

  Future<void> _showSubtitles(PlayerSubtitles subtitles) async {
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
  }

  WatchEntry? _entry({bool finished = false}) {
    final file = _file;
    final state = _player?.state;
    if (file == null || state == null || state.position < _minWatched) {
      return null;
    }
    return WatchEntry(
      group: widget.group,
      release: widget.release,
      fileName: file.name,
      position: finished ? state.duration : state.position,
      duration: state.duration,
      watchedAt: DateTime.now(),
    );
  }

  Future<void> _poll() async {
    // Відео на паузі, а завантаженням у фоні опікується DownloadService.
    if (_inBackground) return;
    if (++_polls % _savePeriod == 0) {
      final entry = _entry();
      // На паузі місце те саме, писати його знову немає сенсу.
      if (entry != null && entry.position != _savedPosition) {
        _savedPosition = entry.position;
        unawaited(_library.saveEntry(entry));
      }
    }
    final stats = await _torrent.stats();
    if (!mounted) return;
    _status.value = _statusText(stats);
    if (stats.error != null) return _fail(_torrentError(stats.error!));
    await _addSubtitleFiles();
  }

  /// Плеєр приймає доріжки лише до вже відкритого відео.
  Future<void> _addSubtitleFiles() async {
    final video = _file;
    final subtitles = _subtitles;
    final waiting = _subtitleFiles;
    if (_addingSubtitles || waiting.isEmpty) return;
    if (video == null || subtitles == null) return;
    if (_player!.state.duration == Duration.zero) return;
    _addingSubtitles = true;
    try {
      final ready = <SubtitleFile>[];
      final left = <TorrentFile>[];
      for (final file in waiting) {
        final bytes = await _torrent.subtitle(file.index);
        if (bytes == null) {
          left.add(file);
        } else {
          ready.add(readSubtitles(file, video, bytes));
        }
      }
      // Тим часом могла ввімкнутися наступна серія.
      if (!mounted || !identical(waiting, _subtitleFiles)) return;
      _subtitleFiles = left;
      await subtitles.addFiles(ready);
      if (mounted) subtitles.loading = _subtitleFiles.isNotEmpty;
    } on PlatformException catch (e) {
      appLog.add('Субтитри', e);
    } finally {
      _addingSubtitles = false;
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on SourceException catch (e) {
      _fail('Не вдалося отримати торент: ${statusText(e.status)}');
    } on PlatformException catch (e) {
      // Людині показуємо коротке пояснення, а причина лишається в журналі.
      appLog.add('Рушій', e);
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
    appLog.add('Перегляд', message);
    _statsTimer?.cancel();
    _player?.stop();
    // Повноекранне відео — окремий маршрут, він закрив би повідомлення.
    final route = ModalRoute.of(context);
    if (route != null && route.isActive && !route.isCurrent) {
      Navigator.of(context).popUntil((r) => r == route);
    }
    setState(() {
      _failed = true;
      _ready = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final subtitles = _subtitles;
    if (_ready && subtitles != null && _tv) {
      return Scaffold(
        // Відео лежить під прозорим інтерфейсом.
        backgroundColor: Colors.transparent,
        body: TvPlayerControls(
          player: _player!,
          subtitles: subtitles,
          next: _next,
          title: widget.group.name,
        ),
      );
    }
    final video = _ready ? _controller : null;
    return PlayerFrame(
      title: widget.group.name,
      status: video == null ? null : _status,
      desktop: _desktop,
      child: video == null || subtitles == null
          ? _waiting()
          : _desktop
          ? DesktopPlayerControls(
              video: video,
              subtitles: subtitles,
              next: _next,
              title: widget.group.name,
              status: _status,
            )
          : PlayerControls(
              video: video,
              subtitles: subtitles,
              next: _next,
              title: widget.group.name,
              status: _status,
            ),
    );
  }

  String _statusText(TorrentStats? stats) {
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
      final tv = ref.watch(isTvProvider);
      // Плитка має власний відступ 16.
      final edge = TileMetrics.of(context, tv: tv).edge - 16;
      return ListView(
        padding: EdgeInsets.fromLTRB(edge, 0, edge, 16),
        children: [
          for (final file in choices)
            FocusFrame(
              child: ListTile(
                autofocus: file == choices.first,
                shape: const RoundedRectangleBorder(borderRadius: tileRadius),
                leading: const Icon(Icons.play_circle_outline),
                title: Text(episodeLabel(file.name)),
                subtitle: Text(
                  [
                    formatSize(file.size),
                    if (episodeLabel(file.name) != file.name) file.name,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => _play(file),
              ),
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
