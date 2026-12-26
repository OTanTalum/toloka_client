import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/release_source.dart';
import '../../storage/library_store.dart';
import '../../torrent/torrent_data.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../common/formatting.dart';
import '../common/motion.dart';
import '../common/theme.dart';
import '../player/player_page.dart';
import '../providers.dart';
import 'title_page.dart';

/// Дії з фільмом і роздачею, спільні для всіх екранів.
extension ReleaseActions on WidgetRef {
  bool canWatch(Release release) =>
      read(sourcesProvider)
          .any((s) => s is TorrentSource && s.id == release.source);

  /// Роздача, яку вмикає кнопка «Дивитися». Серіал починається
  /// з першого наявного сезону, якщо [season] не вибрано.
  Release? pickRelease(TitleGroup group, {int? season}) => bestForWatching(
    _watchable(group, season),
    metered: watch(meteredProvider).value ?? false,
  );

  /// Найкраща роздача кожної якості, від найвищої.
  List<Release> qualityChoices(TitleGroup group, {int? season}) =>
      bestOfEachQuality(_watchable(group, season));

  Iterable<Release> _watchable(TitleGroup group, int? season) {
    final number = season ?? group.seasons?.first;
    return (number == null ? group.releases : group.releasesOf(number)).where(
      canWatch,
    );
  }

  Future<void> openTitle(
    TitleGroup group, {
    required Object heroTag,
    bool complete = false,
  }) => Navigator.of(context).push<void>(
    fadeRoute(
      context,
      TitlePage(group: group, heroTag: heroTag, complete: complete),
    ),
  );

  /// [together] — щойно фільм відкриється, покликати інших.
  Future<void> watchRelease(
    TitleGroup group,
    Release release, {
    bool together = false,
  }) => _play(PlayerPage(group: group, release: release, together: together));

  Future<void> resume(WatchEntry entry, {bool together = false}) => _play(
    PlayerPage(
      group: entry.group,
      release: entry.release,
      fileName: entry.fileName,
      together: together,
    ),
  );

  Future<void> _play(PlayerPage page) =>
      Navigator.of(context).push<void>(fadeRoute(context, page));

  Future<void> openSourcePage(Release release) => openPage(release.sourceUrl);

  Future<void> openPage(Uri url) async {
    if (!read(isTvProvider)) {
      return _launch(url, 'Не вдалося відкрити $url');
    }
    // На телевізорі зазвичай немає браузера.
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Відкрийте на телефоні'),
        content: SizedBox(
          width: 240,
          height: 240,
          child: QrImageView(
            data: '$url',
            backgroundColor: Colors.white,
            semanticsLabel: 'QR-код: $url',
          ),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрити'),
          ),
        ],
      ),
    );
  }

  Future<void> showMagnet(Release release) async {
    final TorrentData torrent;
    try {
      torrent = await read(torrentLoaderProvider)(release);
    } on SourceException catch (e) {
      _notify('Не вдалося отримати торент: ${statusText(e.status)}');
      return;
    }
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (torrent.mayHoldKey)
                const ListTile(
                  leading: Icon(Icons.lock_outline, color: AppColors.accent),
                  title: Text('Не передавайте це посилання іншим'),
                  subtitle: Text('Воно може містити ваш ключ трекера.'),
                ),
              FocusFrame(
                child: ListTile(
                  autofocus: true,
                  leading: const Icon(Icons.download),
                  title: const Text('Відкрити в торент-клієнті'),
                  onTap: () {
                    Navigator.pop(context);
                    _launch(torrent.magnet, 'Не знайдено торент-клієнта');
                  },
                ),
              ),
              FocusFrame(
                child: ListTile(
                  leading: const Icon(Icons.copy),
                  title: const Text('Копіювати magnet'),
                  onTap: () {
                    Navigator.pop(context);
                    Clipboard.setData(ClipboardData(text: '${torrent.magnet}'));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _notify(String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _launch(Uri uri, String failure) async {
    var opened = false;
    try {
      opened = await read(linkOpenerProvider)(uri);
    } catch (_) {
      // Платформа кидає виняток, коли відкрити нічим; показуємо те саме.
    }
    if (!opened) _notify(failure);
  }
}
