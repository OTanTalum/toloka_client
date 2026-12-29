import 'dart:io';
import 'dart:typed_data';

import '../search/models.dart';
import '../search/title_parser.dart';
import 'torrent_data.dart';

/// [Release.source] торента, який людина відкрила з власного файлу.
const ownTorrentSource = 'file';

final _videoExtension = RegExp(
  r'\.(?:mkv|mp4|avi|m4v|mov|webm|ts|m2ts|mpe?g|wmv)$',
  caseSensitive: false,
);

final _separator = RegExp(r'[/\\]');

/// Роздача, про яку відомо лише те, що є в самому файлі.
Release ownRelease(TorrentFileData torrent) => describeRelease(
  id: torrent.hash,
  source: ownTorrentSource,
  title: switch (torrent.name?.replaceFirst(_videoExtension, '').trim()) {
    final name? when name.isNotEmpty => name,
    _ => 'Власний торент',
  },
  sourceUrl: Uri.parse('urn:btih:${torrent.hash}'),
);

/// Власні торент-файли людини. Узяти їх знову нізвідки, тож вони лежать,
/// доки фільм є в історії: інакше його не вдалося б продовжити.
class OwnTorrents {
  const OwnTorrents(this._directory);

  /// Більших торент-файлів не буває, а помилково вибраний фільм
  /// не вмістився б у пам'ять.
  static const maxBytes = 16 * 1024 * 1024;

  /// Щойно відкритого фільму в історії ще немає.
  static const _grace = Duration(days: 1);

  final Future<Directory> Function() _directory;

  Future<void> save(Release release, Uint8List bytes) async {
    final file = await _file(release.id);
    await file.parent.create(recursive: true);
    // Перейменування не лишає напівзаписаного файлу.
    final draft = File('${file.path}.new');
    await draft.writeAsBytes(bytes, flush: true);
    await draft.rename(file.path);
  }

  Future<TorrentData?> load(Release release) async {
    final file = await _file(release.id);
    return await file.exists()
        ? TorrentFileData.parse(await file.readAsBytes())
        : null;
  }

  /// Видаляє файли фільмів, яких уже немає в історії.
  Future<void> prune(Set<String> watched) async {
    final directory = await _directory();
    if (!await directory.exists()) return;
    final keep = {for (final id in watched) _name(id)};
    final old = DateTime.now().subtract(_grace);
    await for (final file in directory.list()) {
      if (file is File &&
          !keep.contains(file.path.split(_separator).last) &&
          (await file.lastModified()).isBefore(old)) {
        await file.delete();
      }
    }
  }

  Future<void> clear() async {
    final directory = await _directory();
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  Future<File> _file(String id) async =>
      File('${(await _directory()).path}/${_name(id)}');

  static String _name(String id) => '${Uri.encodeComponent(id)}.torrent';
}
