import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Тека, у якій лежить застосунок.
Directory get applicationDirectory => File(Platform.resolvedExecutable).parent;

/// Рушій для комп'ютера: той самий код Kotlin, що й на Android, але окремим
/// процесом. Протокол описано в `desktop_engine/src/main/kotlin/Main.kt`.
class DesktopEngine {
  DesktopEngine({this.start = _startBundled});

  /// Замінюється в тестах.
  final Future<Process> Function() start;

  Future<Process>? _process;
  final _waiting = <int, Completer<Object?>>{};
  int _lastId = 0;

  Future<Object?> call(
    String method, [
    Map<String, Object?> arguments = const {},
  ]) async {
    // Нічого не запущено — нічого й закривати.
    if (method == 'close' && _process == null) return null;
    final process = await (_process ??= _launch());
    final id = ++_lastId;
    final answer = _waiting[id] = Completer();
    process.stdin.writeln(
      jsonEncode({
        'id': id,
        'method': method,
        'args': {
          for (final MapEntry(:key, :value) in arguments.entries)
            key: value is Uint8List ? base64Encode(value) : value,
        },
      }),
    );
    final result = await answer.future;
    return method == 'subtitle' && result != null
        ? base64Decode(result as String)
        : result;
  }

  Future<Process> _launch() async {
    final Process process;
    try {
      process = await start();
    } on IOException catch (e) {
      _process = null;
      throw PlatformException(code: 'failed', message: '$e');
    }
    // Запис у завершений процес; про нього вже повідомив stdout.
    process.stdin.done.ignore();
    process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) => debugPrint('Engine: $line'));
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_receive, onDone: _stopped);
    return process;
  }

  void _receive(String line) {
    final response = jsonDecode(line) as Map<String, Object?>;
    final answer = _waiting.remove(response['id']);
    if (response['error'] case final String code) {
      answer?.completeError(
        PlatformException(
          code: code,
          message: response['message'] as String?,
          details: response['details'],
        ),
      );
    } else {
      answer?.complete(response['result']);
    }
  }

  /// Наступний виклик запустить новий процес.
  void _stopped() {
    _process = null;
    final waiting = _waiting.values.toList();
    _waiting.clear();
    for (final answer in waiting) {
      answer.completeError(
        PlatformException(code: 'failed', message: 'Engine stopped'),
      );
    }
  }
}

Future<Process> _startBundled() async {
  final engine = '${applicationDirectory.path}/engine';
  final data = await getApplicationCacheDirectory();
  final windows = Platform.isWindows;
  return Process.start(
    // java.exe відкрив би вікно консолі.
    '$engine/runtime/bin/${windows ? 'javaw.exe' : 'java'}',
    [
      '-Xmx256m',
      '-XX:+UseSerialGC',
      '-Dlibtorrent4j.jni.path=$engine/lib/libtorrent4j.${windows ? 'dll' : 'so'}',
      '-cp',
      '$engine/lib/*',
      'io.github.otantalum.toloka_client.MainKt',
      '${data.path}/engine',
    ],
  );
}
