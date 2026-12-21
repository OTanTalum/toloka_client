import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../search/models.dart';
import '../sources/release_source.dart';
import '../torrent/torrent_player.dart';
import 'formatting.dart';
import 'providers.dart';

/// Перегляд торента під час завантаження.
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, required this.release});

  final Release release;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  late final TorrentPlayer _torrent = ref.read(torrentPlayerProvider);
  Player? _player;
  VideoController? _video;
  Timer? _statsTimer;
  StreamSubscription<String>? _errors;

  List<TorrentVideo>? _choices;
  TorrentStats? _stats;
  String _message = 'Отримуємо торент…';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _statsTimer?.cancel();
    _errors?.cancel();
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
    videos.sort((a, b) => a.name.compareTo(b.name));
    setState(() => _choices = videos);
  });

  Future<void> _play(TorrentVideo file) => _guard(() async {
    setState(() {
      _choices = null;
      _message = 'Шукаємо учасників роздачі…';
    });
    final url = await _torrent.stream(file.index);
    if (!mounted) return;
    final player = _player = Player();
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
      // Рідкісна роздача може довго віддавати потрібну частину.
      await native.setProperty('network-timeout', '600');
    }
    await player.open(Media('$url'));
    if (!mounted) return;
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    setState(() => _video = video);
  });

  Future<void> _poll() async {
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
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.release.title, overflow: TextOverflow.ellipsis),
        actions: [if (video != null) _tracks(video.player)],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: video == null ? _waiting() : Video(controller: video),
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

  Widget _tracks(Player player) => StreamBuilder<Tracks>(
    stream: player.stream.tracks,
    initialData: player.state.tracks,
    builder: (context, snapshot) {
      final tracks = snapshot.data!;
      return PopupMenuButton<VoidCallback>(
        tooltip: 'Звук і субтитри',
        icon: const Icon(Icons.subtitles_outlined),
        onSelected: (select) => select(),
        itemBuilder: (_) => [
          const PopupMenuItem(enabled: false, child: Text('Звук')),
          for (final t in tracks.audio.where((t) => int.tryParse(t.id) != null))
            CheckedPopupMenuItem(
              value: () => player.setAudioTrack(t),
              checked: player.state.track.audio.id == t.id,
              child: Text(_trackName(t.id, t.title, t.language)),
            ),
          const PopupMenuItem(enabled: false, child: Text('Субтитри')),
          PopupMenuItem(
            value: () => player.setSubtitleTrack(SubtitleTrack.no()),
            child: const Text('Вимкнути'),
          ),
          for (final t in tracks.subtitle.where(
            (t) => int.tryParse(t.id) != null,
          ))
            CheckedPopupMenuItem(
              value: () => player.setSubtitleTrack(t),
              checked: player.state.track.subtitle.id == t.id,
              child: Text(_trackName(t.id, t.title, t.language)),
            ),
        ],
      );
    },
  );

  String _trackName(String id, String? title, String? language) {
    final name = [?language, ?title].join(' · ');
    return name.isEmpty ? 'Доріжка $id' : name;
  }
}
