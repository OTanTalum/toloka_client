import 'dart:io';

import '../log.dart';
import '../search/models.dart';
import 'torrent_data.dart';

/// Файли .torrent, які вже надіслав трекер: повторний перегляд і наступний
/// вечір із тим самим серіалом не коштують запиту.
///
/// У файлі може бути ключ трекера, тому він лежить у теці застосунку,
/// а вихід з акаунта його видаляє.
class TorrentFiles {
  TorrentFiles(this._directory, {this._now = DateTime.now});

  /// До роздачі серіалу додають серії, і файл тоді змінюється.
  static const maxAge = Duration(days: 1);

  final Future<Directory> Function() _directory;
  final DateTime Function() _now;

  Future<TorrentData?> load(Release release) => _quietly(() async {
    final file = await _file(release);
    if (!await file.exists()) return null;
    if (_now().difference(await file.lastModified()) > maxAge) {
      await file.delete();
      return null;
    }
    return TorrentFileData.parse(await file.readAsBytes());
  });

  Future<void> save(Release release, TorrentData data) => _quietly(() async {
    if (data is! TorrentFileData) return;
    final file = await _file(release);
    await file.parent.create(recursive: true);
    await for (final old in file.parent.list()) {
      if (old is File && _now().difference(await old.lastModified()) > maxAge) {
        await old.delete();
      }
    }
    // Перейменування не лишає напівзаписаного файлу.
    final draft = File('${file.path}.new');
    await draft.writeAsBytes(data.bytes, flush: true);
    await draft.rename(file.path);
  });

  Future<void> remove(Release release) => _quietly(() async {
    final file = await _file(release);
    if (await file.exists()) await file.delete();
  });

  Future<void> clear() async {
    final directory = await _directory();
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  /// Оновлена роздача має інший розмір.
  Future<File> _file(Release release) async => File(
    '${(await _directory()).path}/${release.source}-'
    '${Uri.encodeComponent(release.id)}-${release.sizeBytes ?? 0}.torrent',
  );

  /// Без цих файлів усе працює, лише з зайвим запитом.
  Future<T?> _quietly<T>(Future<T?> Function() action) async {
    try {
      return await action();
    } catch (e) {
      appLog.add('Торент-файли', e);
      return null;
    }
  }
}
