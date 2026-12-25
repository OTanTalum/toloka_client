import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;

import 'sources/release_source.dart';

/// Журнал помилок застосунку. Нікуди не надсилається: людина сама копіює його
/// з налаштувань.
final appLog = AppLog();

class AppLog {
  static const _maxEntries = 300;
  static const _maxMessage = 600;
  static const _stackLines = 12;

  /// Межа між записами у файлі: самі записи бувають у кілька рядків.
  static const _separator = '\u001e';

  final _entries = <String>[];
  File? _file;
  String? _last;

  /// Від найновішого.
  List<String> get entries => _entries.reversed.toList();

  /// Додає записи попередніх запусків і далі пише у [file].
  /// Без файлу журнал живе лише до закриття застосунку.
  void attach(File file) {
    try {
      if (file.existsSync()) {
        _entries.insertAll(
          0,
          file.readAsStringSync().split(_separator).where((e) => e.isNotEmpty),
        );
      }
      _file = file;
      _trim();
      _rewrite();
    } on FileSystemException catch (e) {
      debugPrint('Log: $e');
    }
  }

  /// [area] — частина застосунку, наприклад «Плеєр».
  void add(String area, Object message, [StackTrace? stack]) {
    var text = _withoutSecrets('$message');
    if (text.length > _maxMessage) text = '${text.substring(0, _maxMessage)}…';
    final record = [
      '$area: $text',
      if (stack != null)
        ..._withoutSecrets('$stack').split('\n').take(_stackLines),
    ].join('\n').trim();
    debugPrint(record);
    // Збій, що повторюється щосекунди, витіснив би все інше.
    if (record == _last) return;
    _last = record;
    final time = DateTime.now().toIso8601String().split('.').first;
    final entry = '${time.replaceFirst('T', ' ')} $record';
    _entries.add(entry);
    try {
      if (_trim()) {
        _rewrite();
      } else {
        _file?.writeAsStringSync('$entry$_separator', mode: FileMode.append);
      }
    } on FileSystemException {
      // Диск заповнено; записи лишаються в пам'яті.
    }
  }

  void clear() {
    _entries.clear();
    _last = null;
    try {
      _rewrite();
    } on FileSystemException catch (e) {
      debugPrint('Log: $e');
    }
  }

  /// Прибирає одразу чверть, щоб не переписувати файл після кожного запису.
  bool _trim() {
    if (_entries.length <= _maxEntries) return false;
    _entries.removeRange(0, _entries.length - _maxEntries * 3 ~/ 4);
    return true;
  }

  void _rewrite() => _file?.writeAsStringSync(
    [for (final entry in _entries) '$entry$_separator'].join(),
  );
}

final _query = RegExp(r'(https?://[^\s?]*)\?\S+');
final _secrets = [
  // Magnet і адреса трекера можуть містити особистий ключ.
  (RegExp(r'magnet:\S+'), 'magnet:…'),
  (RegExp(r'/announce[/?]\S+'), '/announce…'),
  (RegExp('cookie:.*', caseSensitive: false), 'cookie: …'),
];

/// Журнал копіюють у чат, тож ключів та імені користувача в ньому не має бути.
String _withoutSecrets(String text) {
  for (final (pattern, replacement) in _secrets) {
    text = text.replaceAll(pattern, replacement);
  }
  // Ключ TMDB та ключі завантаження йдуть у параметрах адреси.
  text = text.replaceAllMapped(_query, (match) => '${match[1]}?…');
  final home =
      Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
  return home == null || home.length < 3 ? text : text.replaceAll(home, '~');
}

/// Записує помилки, яких ніхто не перехопив.
void logUncaughtErrors() {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    appLog.add('Інтерфейс', details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    appLog.add('Застосунок', error, stack);
    return true;
  };
}

/// Екран показує збій провайдера як порожній блок, тож причину видно лише тут.
final class LogObserver extends ProviderObserver {
  const LogObserver();

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    // Очікувані збої мережі та помилки, які лише передав інший провайдер.
    if (error is SourceException || error is ProviderException) return;
    appLog.add('Дані', error, stackTrace);
  }
}
