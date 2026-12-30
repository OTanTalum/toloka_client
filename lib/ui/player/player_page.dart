import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../log.dart';
import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../search/title_parser.dart';
import '../../sources/installed_module.dart';
import '../../sources/release_source.dart';
import '../../storage/library_store.dart';
import '../../together/room_session.dart';
import '../../together/room_view.dart';
import '../../torrent/episodes.dart';
import '../../torrent/film_stream.dart';
import '../../torrent/own_torrents.dart';
import '../../torrent/subtitle_tracks.dart';
import '../../torrent/torrent_player.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../common/formatting.dart';
import '../common/theme.dart';
import '../library/library_state.dart';
import '../providers.dart';
import '../settings/accounts_page.dart';
import '../together/player_room.dart';
import '../together/room_panel.dart';
import '../together/room_providers.dart';
import 'desktop_player_controls.dart';
import 'next_episode.dart';
import 'player_controls.dart';
import 'steered_player.dart';
import 'subtitle_state.dart';
import 'tv_player_controls.dart';
import 'tv_video.dart';

/// Перегляд торента під час завантаження.
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({
    super.key,
    required this.group,
    required this.release,
    this.fileName,
    this.room,
    this.together = false,
  });

  final TitleGroup group;
  final Release release;

  /// Файл, з якого продовжити перегляд; null — вибирає користувач.
  final String? fileName;

  /// Спільний перегляд, до якого приєдналися. Далі ним опікується сторінка.
  final RoomSession? room;

  /// Одразу покликати інших.
  final bool together;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  static const _bufferBytes = 96 * 1024 * 1024;
  static const _backBufferBytes = 48 * 1024 * 1024;

  static const _savePeriod = 10;

  /// Коротший перегляд — випадковий запуск, його не запам'ятовуємо.
  static const _minWatched = Duration(seconds: 10);

  late final FilmStream _film;
  late final LibraryNotifier _library;
  late final NextEpisode _next = NextEpisode(
    onPlay: _playNext,
    onDecline: () {
      if (_room.session case final session? when !session.view.stay) {
        session.stay();
      }
    },
  );
  late final _room = PlayerRoom(isAway: () => _inBackground);

  /// Номер фільму кімнати, який тут відкрито або відкривається.
  int _roomFilm = 0;
  late final LeftRoomNotifier _leftRoom;
  TorrentVideo? _file;

  /// Що відкрити знову після збою.
  late String? _fileName = widget.fileName;

  /// Попереднє відео зупинено, а наступне (чи те саме після збою) ще не відкрито.
  bool _switching = false;

  /// Де було відео, коли рушій востаннє відповідав. Після його збою стан
  /// самого плеєра вже ненадійний.
  ({Duration position, bool playing})? _alive;
  int _polls = 0;
  Duration? _savedPosition;
  SteeredPlayer? _player;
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

  /// Фільм не відкрився, бо на цьому пристрої немає входу на трекер.
  bool _needsLogin = false;

  @override
  void initState() {
    super.initState();
    // dispose уже не може звертатися до ref.
    _film = FilmStream(
      ref.read(torrentPlayerProvider),
      title: widget.group.name,
    );
    _library = ref.read(libraryProvider.notifier);
    _leftRoom = ref.read(leftRoomProvider.notifier);
    _room.addListener(_onRoom);
    if (widget.room case final session?) {
      _roomFilm = session.filmSeq;
      _room.enter(session);
    }
    _start();
  }

  @override
  void dispose() {
    _statsTimer?.cancel();
    _room.removeListener(_onRoom);
    if (_room.session case final session?) {
      final left = (secret: session.secret, title: widget.group.name);
      Future.microtask(() => _leftRoom.remember(left));
    }
    _room.dispose();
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
    _film.close();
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

  /// Кличе інших дивитися те, що відкрито. Повертає причину, якщо не вийшло.
  Future<String?> _startRoom() async {
    if (widget.release.source == ownTorrentSource) {
      return 'фільм відкрито з вашого торент-файлу, а інші його не мають';
    }
    final player = _player;
    final file = _file;
    if (player == null || file == null || !_ready) {
      return 'фільм ще не відкрився';
    }
    final playing = player.state.playing;
    await player.pause();
    String? problem;
    try {
      final server = await ref.read(roomServerProvider.future);
      if (server == null) throw const RoomException(RoomProblem.offline);
      final session = await RoomSession.create(
        server.call,
        film: _roomFilmOf(file),
        position: player.state.position,
        name: await ref.read(viewerNameProvider.future),
      );
      if (!mounted) {
        unawaited(session.leave());
        return null;
      }
      _roomFilm = session.filmSeq;
      _room.enter(session);
      return null;
    } on RoomException catch (e) {
      problem = e.problem.text;
    } on Object catch (e, stack) {
      appLog.add('Спільний перегляд', e, stack);
      problem = RoomProblem.other.text;
    }
    // Кімнати немає, тож людина дивиться далі сама.
    if (mounted && playing && !_inBackground) await player.play();
    return problem;
  }

  RoomFilm _roomFilmOf(TorrentVideo file) => RoomFilm(
    group: widget.group,
    release: widget.release,
    fileName: file.name,
  );

  void _onRoom() {
    final session = _room.session;
    _player
      ?..follower = _room.follower
      ..sharedRate = session?.view.rate;
    if (session == null) return;
    if (session.view.stay && _next.offered) _next.decline();
    if (session.filmSeq != _roomFilm) unawaited(_openRoomFilm(session));
  }

  /// Хтось увімкнув усім іншу серію.
  Future<void> _openRoomFilm(RoomSession session) => _guard(() async {
    // Попередній файл ще відкривається, після нього сторінка спитає знову.
    if (_switching || !_ready) return;
    _roomFilm = session.filmSeq;
    final film = session.film;
    final file = film == null || film.release.id != widget.release.id
        ? null
        : _film.videos.where((v) => v.name == film.fileName).firstOrNull;
    if (file == null) {
      return _fail('Не вдалося ввімкнути те, що дивляться інші');
    }
    if (_entry(_player!.state.duration) case final entry?) {
      unawaited(_library.saveEntry(entry));
    }
    if (await _stop(_statusText(null))) await _load(file);
  });

  /// Після входу на трекер або збою.
  void _retry() {
    setState(() {
      _failed = _needsLogin = false;
      _message = 'Отримуємо торент…';
    });
    // Причиною міг бути й застарілий торент-файл.
    unawaited(
      ref.read(torrentFilesProvider).remove(widget.release).then((_) {
        if (mounted) _start();
      }),
    );
  }

  Future<void> _login() async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => const AccountsPage()));
    if (mounted) _retry();
  }

  Future<void> _start() => _guard(() async {
    final data = await ref.read(torrentLoaderProvider)(widget.release);
    if (!mounted) return;
    setState(() => _message = 'Читаємо список файлів…');
    final files = await _film.open(data);
    final videos = installedModule.collapseCopies(widget.release.source)
        ? withoutCopies(files)
        : files;
    if (!mounted) return;
    // Доки тут був збій, решта могла ввімкнути іншу серію.
    if (_room.session case final session?) {
      final film = session.film;
      if (film == null || film.release.id != widget.release.id) {
        return _fail('Не вдалося ввімкнути те, що дивляться інші');
      }
      _roomFilm = session.filmSeq;
      _fileName = film.fileName;
    }
    if (videos.length == 1) return _play(videos.single);
    if (videos.where((v) => v.name == _fileName).firstOrNull case final file?) {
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
    if (_room.session case final session?) {
      // Серія ввімкнеться, коли кімната це підтвердить. Просять усі, а
      // перемикається вона раз.
      if (!await session.show(_roomFilmOf(file)) && mounted) {
        _next.prepare(file);
      }
      return;
    }
    final duration = _player!.state.duration;
    if (_entry(duration) case final entry?) {
      unawaited(_library.saveEntry(entry));
    }
    if (await _stop(_statusText(null))) await _load(file);
  });

  /// Рушій зупинився посеред фільму: запускає його знову й вертається на те
  /// саме місце.
  Future<void> _recover() => _guard(() async {
    final file = _file!;
    final (:position, :playing) =
        _alive ?? (position: _player!.state.position, playing: true);
    if (_entry(position) case final entry?) {
      unawaited(_library.saveEntry(entry));
    }
    if (!_film.mayRecover()) {
      return _fail(
        'Торент-рушій знову зупинився. Місце перегляду збережено, '
        'відкрийте фільм ще раз.',
      );
    }
    if (await _stop('Рушій зупинився, відновлюємо перегляд…')) {
      await _load(file, at: position, playing: playing);
    }
  });

  /// false — сторінку вже закрито.
  Future<bool> _stop(String status) async {
    _statsTimer?.cancel();
    _statsTimer = null;
    _switching = true;
    _room.detach();
    _status.value = status;
    await _player!.stop();
    return mounted;
  }

  /// Без [at] продовжує зі збереженого місця.
  Future<void> _load(
    TorrentVideo file, {
    Duration? at,
    bool playing = true,
  }) async {
    _fileName = file.name;
    final limit = await ref.read(videoLimitProvider.future);
    if (!mounted) return;
    final url = await _film.start(file, limit: limit);
    final library = await ref.read(libraryProvider.future);
    final store = ref.read(libraryStoreProvider);
    final subtitleDelay = await store.subtitleDelay(widget.release, file.name);
    if (!mounted) return;
    _file = file;
    _savedPosition = null;
    _alive = null;
    final player = _player ?? await _createPlayer();
    await _subtitles?.restart(subtitleDelay);
    if (!mounted) return;
    _subtitles?.loading = _film.waitsForSubtitles;
    _switching = false;
    await player.open(
      Media(
        '$url',
        start:
            at ??
            _room.session?.position ??
            library.positionOf(widget.release, file.name) ??
            Duration.zero,
      ),
      // Застосунок могли згорнути, поки торент відкривався.
      // Під час спільного перегляду рушають усі разом.
      play: playing && !_inBackground && !_room.active,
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
    if (!mounted || _switching) return;
    _next.prepare(_after(file));
    _room.attach(PlayerRoomVideo(player.platform!));
    // Поки файл відкривався, кімната могла піти далі.
    _onRoom();
    if (widget.together && !_invited) {
      _invited = true;
      await _invite();
    }
  }

  bool _invited = false;

  Future<void> _invite() async {
    final problem = await _startRoom();
    if (!mounted) return;
    if (problem != null) return _room.say('Не вдалося покликати: $problem');
    await showRoomPanel(context, room: _room, onStart: _startRoom);
  }

  /// Кілька файлів фільму — це частини або доповнення, їх не чіпаємо.
  TorrentVideo? _after(TorrentVideo file) =>
      widget.group.kind == TitleKind.series ||
          parseKind(file.name) == TitleKind.series
      ? nextEpisode(_film.videos, file)
      : null;

  Future<Player> _createPlayer() async {
    final player = _player = SteeredPlayer(
      ref.read(playerFactoryProvider)(
        const PlayerConfiguration(bufferSize: _bufferBytes),
      ),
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
      // Під час переходу відео зупиняємо ми самі.
      if (!completed || _switching) return;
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

  /// [at] — місце, якщо не те, що зараз у плеєрі.
  WatchEntry? _entry([Duration? at]) {
    final file = _file;
    final state = _player?.state;
    if (file == null || state == null) return null;
    final position = at ?? state.position;
    if (position < _minWatched) return null;
    return WatchEntry(
      group: widget.group,
      release: widget.release,
      fileName: file.name,
      position: position,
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
    final timer = _statsTimer;
    final TorrentStats stats;
    try {
      stats = await _film.stats();
    } on PlatformException catch (e) {
      // Відповідь на запит до попередньої серії вже нічого не означає.
      if (!mounted || !identical(timer, _statsTimer)) return;
      appLog.add('Рушій', e);
      return _recover();
    }
    if (!mounted || !identical(timer, _statsTimer)) return;
    final state = _player!.state;
    if (state.duration > Duration.zero) {
      _alive = (position: state.position, playing: state.playing);
    }
    _status.value = _statusText(stats);
    if (stats.tracker case final reason? when stats.peers == 0) {
      appLog.add('Трекер', reason);
    }
    if (stats.error != null) return _fail(_torrentError(stats.error!));
    await _addSubtitleFiles();
  }

  /// Плеєр приймає доріжки лише до вже відкритого відео.
  Future<void> _addSubtitleFiles() async {
    final subtitles = _subtitles;
    if (subtitles == null || !_film.waitsForSubtitles) return;
    if (_player!.state.duration == Duration.zero) return;
    try {
      final ready = await _film.readySubtitles();
      if (!mounted || ready.isEmpty) return;
      await subtitles.addFiles(ready);
      if (mounted) subtitles.loading = _film.waitsForSubtitles;
    } on PlatformException catch (e) {
      appLog.add('Субтитри', e);
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on SourceException catch (e) {
      _needsLogin = e.status == SourceStatus.authRequired;
      _fail('Не вдалося отримати торент: ${statusText(e.status)}');
    } on PlatformException catch (e) {
      // Рушій скасував роботу, бо сторінку закрили.
      if (!mounted) return;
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
    } on Object catch (e, stack) {
      if (!mounted) return;
      appLog.add('Перегляд', e, stack);
      _fail('Не вдалося відкрити фільм');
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
    _statsTimer = null;
    _player?.stop();
    _room.detach(failed: true);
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
          room: _room,
          onStartRoom: _startRoom,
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
              room: _room,
              onStartRoom: _startRoom,
              title: widget.group.name,
              status: _status,
            )
          : PlayerControls(
              video: video,
              subtitles: subtitles,
              next: _next,
              room: _room,
              onStartRoom: _startRoom,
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
    if (stats.peers == 0) {
      return stats.tracker == null
          ? '$percent · шукаємо учасників роздачі…'
          : '$percent · трекер не дав учасників: ${stats.tracker}';
    }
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
            if (_room.active) ...[
              if (!_failed)
                const Text(
                  'Щойно фільм відкриється, він стане на спільну хвилину.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                )
              else if (_needsLogin)
                FilledButton(
                  autofocus: true,
                  onPressed: _login,
                  child: const Text('Увійти на трекер'),
                )
              else
                FilledButton(
                  autofocus: true,
                  onPressed: _retry,
                  child: const Text('Спробувати ще'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
