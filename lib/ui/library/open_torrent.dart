import 'dart:typed_data';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../log.dart';
import '../../search/title_group.dart';
import '../../torrent/own_torrents.dart';
import '../../torrent/torrent_data.dart';
import '../common/device.dart';
import '../common/theme.dart';
import '../providers.dart';
import '../title/release_actions.dart';

/// Вміст вибраного файлу; null — людина передумала. Від завеликого файлу
/// лишається тільки початок, трохи довший за [OwnTorrents.maxBytes].
typedef TorrentPicker = Future<Uint8List?> Function();

final torrentPickerProvider = Provider<TorrentPicker>(
  (_) => runsOnDesktop ? _pickOnDesktop : _pickOnAndroid,
);

/// Готовий плагін для Android читає в пам'ять увесь файл, хоч би який
/// він був, тому там вікно вибору відкриває MainActivity.
Future<Uint8List?> _pickOnAndroid() =>
    const MethodChannel('toloka_client/device')
        .invokeMethod<Uint8List>('pickFile', OwnTorrents.maxBytes + 1);

Future<Uint8List?> _pickOnDesktop() async {
  final file = await FileSelectorPlatform.instance.openFile(
    acceptedTypeGroups: const [
      XTypeGroup(label: 'Торент-файли', extensions: ['torrent']),
    ],
  );
  if (file == null) return null;
  final bytes = BytesBuilder(copy: false);
  await file.openRead(0, OwnTorrents.maxBytes + 1).forEach(bytes.add);
  return bytes.takeBytes();
}

/// Вмикає фільм із торент-файлу, який людина має на пристрої.
class OpenTorrentButton extends ConsumerStatefulWidget {
  const OpenTorrentButton({super.key});

  @override
  ConsumerState<OpenTorrentButton> createState() => _OpenTorrentButtonState();
}

class _OpenTorrentButtonState extends ConsumerState<OpenTorrentButton> {
  bool _busy = false;

  Future<void> _open() async {
    // Кнопка лишається увімкненою, щоб пульт не втрачав фокуса.
    if (_busy) return;
    _busy = true;
    try {
      final bytes = await ref.read(torrentPickerProvider)();
      if (bytes == null || !mounted) return;
      if (bytes.length > OwnTorrents.maxBytes) throw const FormatException();
      final release = ownRelease(TorrentFileData.parse(bytes));
      await ref.read(ownTorrentsProvider).save(release, bytes);
      if (!mounted) return;
      _busy = false;
      await ref.watchRelease(groupReleases([release]).single, release);
    } on FormatException {
      _say('Це не торент-файл або він пошкоджений');
    } on PlatformException catch (e) {
      appLog.add('Власний торент', e);
      _say(
        e.code == 'no_picker'
            ? 'На цьому пристрої немає застосунку для вибору файлів'
            : 'Не вдалося прочитати файл',
      );
    } on Object catch (e, stack) {
      appLog.add('Власний торент', e, stack);
      _say('Не вдалося відкрити файл');
    } finally {
      _busy = false;
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: AppColors.surfaceHigh,
      foregroundColor: AppColors.text,
    ),
    onPressed: _open,
    icon: const Icon(Icons.file_open_outlined),
    label: const Text('Відкрити торент-файл'),
  );
}
