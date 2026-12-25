import 'dart:convert';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';

import 'account.dart';

enum ServerProblem {
  unreachable('сервер не відповідає'),
  clock('час на пристрої неправильний, перевірте годинник'),
  removed('цей пристрій від’єднано'),
  notFound('не знайдено'),
  taken('уже використано'),
  limit('забагато спроб, зачекайте 10 хвилин'),
  other('сервер відповів помилкою');

  const ServerProblem(this.text);

  final String text;
}

class ServerException implements Exception {
  const ServerException(this.problem);

  final ServerProblem problem;

  @override
  String toString() => problem.text;
}

/// Запити до сервера (github.com/OTanTalum/kinotoloka-server) від імені
/// акаунта. HTTPS у домашнього сервера немає, тому кожен запит підписано,
/// а приватні дані перед відправленням запечатує [Box].
class ServerClient {
  ServerClient(this._dio, this.url, this.account);

  static const _timeout = Duration(seconds: 20);

  final Dio _dio;
  final Uri url;
  final Account account;

  late final Future<SimpleKeyPair> _keys = Ed25519().newKeyPairFromSeed(
    account.derive('sign'),
  );

  late final _box = Box(account.derive('records'));

  /// Доказ, що пристрій від'єднав хтось із ключем акаунта. Сервер віддає його
  /// разом із відмовою: саму відмову може надіслати й роутер.
  Future<String> removalMark(String device) =>
      _box.seal(true, _removal(device));

  static String _removal(String device) => 'removed|$device';

  /// [timeout] — скільки чекати на відповідь.
  Future<Map<String, Object?>> call(
    String method,
    String path, {
    Object? body,
    Duration timeout = _timeout,
  }) async {
    final data = body == null ? '' : jsonEncode(body);
    return _send(
      method,
      path,
      data,
      await headers(method, path, data),
      timeout,
    );
  }

  /// Запит пристрою, який ще не має акаунта людини.
  Future<Map<String, Object?>> callUnsigned(
    String method,
    String path, {
    Object? body,
  }) => _send(
    method,
    path,
    body == null ? '' : jsonEncode(body),
    const {},
    _timeout,
  );

  /// Підпис. Параметри після «?» до нього не входять.
  Future<Map<String, String>> headers(
    String method,
    String path,
    String body,
  ) async {
    final keys = await _keys;
    final id = encodeBytes((await keys.extractPublicKey()).bytes);
    final time = '${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    final text = [
      'kinotoloka-2',
      method,
      path.split('?').first,
      id,
      account.device,
      time,
      '${hash.sha256.convert(utf8.encode(body))}',
    ].join('\n');
    final signature = await Ed25519().sign(utf8.encode(text), keyPair: keys);
    return {
      'X-Account': id,
      'X-Device': account.device,
      'X-Time': time,
      'X-Signature': encodeBytes(signature.bytes),
    };
  }

  Future<Map<String, Object?>> _send(
    String method,
    String path,
    String body,
    Map<String, String> headers,
    Duration timeout,
  ) async {
    final Response<String> response;
    try {
      response = await _dio.requestUri(
        url.resolve(path),
        data: body.isEmpty ? null : body,
        options: Options(
          method: method,
          contentType: body.isEmpty ? null : Headers.jsonContentType,
          headers: headers,
          responseType: ResponseType.plain,
          sendTimeout: timeout,
          receiveTimeout: timeout,
          validateStatus: (_) => true,
          followRedirects: false,
        ),
      );
    } on DioException {
      throw const ServerException(ServerProblem.unreachable);
    }
    if (response.statusCode == 403 &&
        headers.isNotEmpty &&
        await _box.open(response.data ?? '', _removal(account.device)) ==
            true) {
      throw const ServerException(ServerProblem.removed);
    }
    if (response.statusCode != 200) {
      throw ServerException(switch (response.statusCode) {
        404 => ServerProblem.notFound,
        409 => ServerProblem.clock,
        410 => ServerProblem.taken,
        429 => ServerProblem.limit,
        _ => ServerProblem.other,
      });
    }
    try {
      return jsonDecode(response.data!) as Map<String, Object?>;
    } on Object {
      // За цією адресою відповідає щось інше.
      throw const ServerException(ServerProblem.other);
    }
  }
}
