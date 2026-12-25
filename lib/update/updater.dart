import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../search/models.dart';
import '../sources/release_source.dart';
import '../sources/source_http.dart';
import '../torrent/desktop_engine.dart' show applicationDirectory;

final _latest = Uri.https(
  'api.github.com',
  '/repos/OTanTalum/toloka_client/releases/latest',
);

/// Файл нової версії. [sha256] GitHub рахує сам під час публікації.
typedef Update = ({String version, String name, Uri url, String sha256});

/// Назва файлу в релізі для цього пристрою; null — оновлень для нього немає.
/// Ті самі назви задає `.github/workflows/release.yml`.
String? get updateAsset => switch (Abi.current()) {
  // Розпаковану збірку замінити одним файлом не можна.
  Abi.linuxX64 when _appImage != null => 'toloka-linux.AppImage',
  Abi.windowsX64 => 'toloka-setup.exe',
  Abi.androidArm64 => 'toloka-arm64.apk',
  Abi.androidArm => 'toloka-arm32.apk',
  _ => null,
};

/// Файл AppImage, з якого запущено застосунок.
String? get _appImage => Platform.environment['APPIMAGE'];

/// Нові версії з публічних релізів на GitHub.
class Updater {
  Updater(
    this._dio,
    this._asset, {
    this._directory = _updateDirectory,
    this._install = _runInstaller,
  });

  final Dio _dio;
  final String _asset;
  final Future<Directory> Function() _directory;
  final Future<void> Function(File file) _install;

  /// null — [current] найновіша. Збій передає [SourceException].
  Future<Update?> check(String current) async {
    final response = await sourceRequest(
      _dio,
      _latest,
      headers: const {'Accept': 'application/vnd.github+json'},
      cancel: CancelSignal(),
    );
    // Ще немає жодного релізу.
    if (response.statusCode == 404) return null;
    // Без входу GitHub дозволяє 60 запитів на годину з однієї адреси.
    if (response.statusCode == 403) {
      throw const SourceException(SourceStatus.rateLimited);
    }
    ensureSuccess(response);
    final update = parseRelease(responseText(response), _asset);
    return isNewer(update.version, current) ? update : null;
  }

  /// Уже завантажений файл не качається вдруге: користувач міг відкласти
  /// встановлення або спершу дозволяти його в налаштуваннях системи.
  Future<File> download(
    Update update, {
    void Function(double progress)? onProgress,
  }) async {
    final directory = await _directory();
    final file = File('${directory.path}/${update.name}');
    if (await _matches(file, update)) return file;
    try {
      await _dio.downloadUri(
        update.url,
        file.path,
        onReceiveProgress: (received, total) {
          if (total > 0) onProgress?.call(received / total);
        },
        options: Options(receiveTimeout: const Duration(seconds: 30)),
      );
    } on DioException catch (e) {
      throw SourceException(switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout => SourceStatus.timeout,
        DioExceptionType.connectionError => SourceStatus.offline,
        _ => SourceStatus.failed,
      });
    }
    if (!await _matches(file, update)) {
      await file.delete();
      throw const SourceException(SourceStatus.failed);
    }
    return file;
  }

  /// На комп'ютері закриває застосунок, на Android відкриває системний запит.
  Future<void> install(File file) => _install(file);

  Future<void> clear() async {
    final directory = await _directory();
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  static Future<bool> _matches(File file, Update update) async =>
      await file.exists() &&
      '${await sha256.bind(file.openRead()).first}' == update.sha256;
}

/// Файл [asset] з відповіді GitHub про останній реліз.
Update parseRelease(String body, String asset) {
  try {
    final release = jsonDecode(body) as Map;
    final file = (release['assets'] as List).cast<Map>().firstWhere(
      (a) => a['name'] == asset,
    );
    final [algorithm, digest] = (file['digest'] as String).split(':');
    if (algorithm != 'sha256') throw FormatException(algorithm);
    return (
      version: (release['tag_name'] as String).replaceFirst('v', ''),
      name: asset,
      url: Uri.parse(file['browser_download_url'] as String),
      sha256: digest,
    );
  } on FormatException {
    throw const SourceException(SourceStatus.parseError);
  } on TypeError {
    throw const SourceException(SourceStatus.parseError);
  } on StateError {
    throw const SourceException(SourceStatus.parseError);
  }
}

/// Порівнює версії на зразок «1.10.0» почислово.
bool isNewer(String version, String current) {
  List<int> parts(String v) => [
    for (final part in v.split('+').first.split('.')) int.tryParse(part) ?? 0,
  ];
  final a = parts(version);
  final b = parts(current);
  for (var i = 0; i < a.length || i < b.length; i++) {
    final difference = (i < a.length ? a[i] : 0) - (i < b.length ? b[i] : 0);
    if (difference != 0) return difference > 0;
  }
  return false;
}

/// Цю теку на Android відкриває для встановлювача `res/xml/update_paths.xml`.
Future<Directory> _updateDirectory() async =>
    Directory('${(await getTemporaryDirectory()).path}/toloka_update');

Future<void> _runInstaller(File file) async {
  if (Platform.isAndroid) {
    await const MethodChannel('toloka_client/device')
        .invokeMethod<void>('install', file.path);
    return;
  }
  if (Platform.isLinux) {
    await replaceAppImage(file, _appImage!);
    // Нова версія не відкриється, доки працює ця: вікно може бути лише одне.
    await Process.start('/bin/sh', [
      '-c',
      r'while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; exec "$2"',
      'sh',
      '$pid',
      _appImage!,
    ], mode: ProcessStartMode.detached);
    await ServicesBinding.instance.exitApplication(AppExitType.required);
    return;
  }
  // Інсталятор чекає, доки застосунок закриється, оновлює саме цю теку
  // й запускає нову версію. Див. windows/installer.nsi.
  await Process.start(
    file.path,
    const [],
    environment: {'TOLOKA_UPDATE': applicationDirectory.path},
    mode: ProcessStartMode.detached,
  );
  await ServicesBinding.instance.exitApplication(AppExitType.required);
}

/// Ставить [file] на місце [target]. Запущений файл не можна змінювати, лише
/// підмінити, а перейменування діє тільки в межах одного диска.
Future<void> replaceAppImage(File file, String target) async {
  final fresh = File('$target.new');
  try {
    await file.copy(fresh.path);
    final chmod = await Process.run('chmod', ['755', fresh.path]);
    if (chmod.exitCode != 0) throw FileSystemException('chmod', fresh.path);
    await fresh.rename(target);
  } on IOException {
    if (await fresh.exists()) await fresh.delete();
    throw const SourceException(SourceStatus.failed);
  }
}
