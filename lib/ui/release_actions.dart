import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../search/models.dart';
import '../search/title_group.dart';
import '../sources/release_source.dart';
import '../storage/library_store.dart';
import '../torrent/torrent_data.dart';
import 'device.dart';
import 'formatting.dart';
import 'player_page.dart';
import 'providers.dart';
import 'theme.dart';
import 'title_page.dart';

/// Дії з фільмом і роздачею, спільні для всіх екранів.
extension ReleaseActions on WidgetRef {
  bool canWatch(Release release) =>
      read(sourcesProvider)
          .any((s) => s is TorrentSource && s.id == release.source);

  /// Роздача, яку вмикає кнопка «Дивитися». Серіал починається
  /// з першого наявного сезону, якщо [season] не вибрано.
  Release? pickRelease(TitleGroup group, {int? season}) {
    final number = season ?? group.seasons?.first;
    return bestForWatching(
      (number == null ? group.releases : group.releasesOf(number)).where(
        canWatch,
      ),
      metered: watch(meteredProvider).value ?? false,
    );
  }

  Future<void> openTitle(
    TitleGroup group, {
    required Object heroTag,
    bool complete = false,
  }) => Navigator.of(context).push<void>(
    PageRouteBuilder(
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
      reverseTransitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) =>
          TitlePage(group: group, heroTag: heroTag, complete: complete),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );

  Future<void> watchRelease(TitleGroup group, Release release) =>
      _play(PlayerPage(group: group, release: release));

  Future<void> resume(WatchEntry entry) => _play(
    PlayerPage(
      group: entry.group,
      release: entry.release,
      fileName: entry.fileName,
    ),
  );

  Future<void> _play(PlayerPage page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  Future<void> openSourcePage(Release release) async {
    if (!read(isTvProvider)) {
      return _launch(
        release.sourceUrl,
        'Не вдалося відкрити ${release.sourceUrl}',
      );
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
            data: '${release.sourceUrl}',
            backgroundColor: Colors.white,
            semanticsLabel: 'QR-код: ${release.sourceUrl}',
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
              if (torrent.isPrivate)
                const ListTile(
                  leading: Icon(Icons.lock_outline, color: AppColors.accent),
                  title: Text('Не передавайте це посилання іншим'),
                  subtitle: Text('Воно може містити ваш ключ трекера.'),
                ),
              ListTile(
                autofocus: true,
                leading: const Icon(Icons.download),
                title: const Text('Відкрити в торент-клієнті'),
                onTap: () {
                  Navigator.pop(context);
                  _launch(torrent.magnet, 'Не знайдено торент-клієнта');
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Копіювати magnet'),
                onTap: () {
                  Navigator.pop(context);
                  Clipboard.setData(ClipboardData(text: '${torrent.magnet}'));
                },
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
