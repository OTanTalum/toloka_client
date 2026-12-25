import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show Uint8List;

/// Адреса власного сервера спільної історії й код доступу до нього.
class ServerAccess {
  const ServerAccess(this.url, this.code);

  /// null — адреса або код набрані з помилкою.
  static ServerAccess? parse(String address, String code) {
    final url = _url(address.trim());
    final digits = code.replaceAll(RegExp(r'\D'), '');
    return url == null || digits.length != _codeLength
        ? null
        : ServerAccess(url, digits);
  }

  static const _codeLength = 20;
  static const _port = 8787;

  final Uri url;
  final String code;

  static Uri? _url(String address) {
    if (address.isEmpty || address.contains(RegExp(r'\s'))) return null;
    final uri = Uri.tryParse(
      address.contains('://') ? address : 'http://$address',
    );
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme == 'https') return uri;
    if (uri.scheme != 'http') return null;
    // Uri не розрізняє пропущений порт і явний 80.
    final explicitPort =
        RegExp(r':\d+$').hasMatch(uri.authority) ||
        RegExp(r':80(/|$)').hasMatch(address);
    return explicitPort ? uri : uri.replace(port: _port);
  }

  Uri get _sync {
    final path = url.path.replaceFirst(RegExp(r'/+$'), '');
    return url.replace(path: '$path/v1/sync');
  }

  static ServerAccess? fromJson(String? data) {
    if (data == null) return null;
    return switch (jsonDecode(data)) {
      {'url': final String url, 'code': final String code} => ServerAccess(
        Uri.parse(url),
        code,
      ),
      _ => null,
    };
  }

  String toJson() => jsonEncode({'url': '$url', 'code': code});
}

enum ServerProblem {
  unreachable('сервер не відповідає'),
  wrongCode('код не підходить'),
  clock('час на пристрої та сервері відрізняється, перевірте годинник'),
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

/// Обмін із сервером історії (github.com/OTanTalum/kinotoloka-server).
///
/// Повідомлення: nonce (12 байтів), далі AES-256-GCM від gzip від JSON. Ключ
/// обидві сторони отримують із коду, а сам код у мережу не йде, тому обмін
/// безпечний і без HTTPS.
class HistoryServer {
  const HistoryServer(this._dio);

  static const _nonceLength = 12;
  static final _cipher = AesGcm.with256bits();

  final Dio _dio;

  Future<Map<String, Object?>> sync(
    ServerAccess access,
    Map<String, Object?> request,
  ) async {
    final key = SecretKey(
      sha256.convert(utf8.encode('kinotoloka-sync-1:${access.code}')).bytes,
    );
    final message = await seal(key, request, utf8.encode('request'));
    final Response<List<int>> response;
    try {
      response = await _dio.postUri(
        access._sync,
        data: Stream.value(message),
        options: Options(
          contentType: 'application/octet-stream',
          headers: {Headers.contentLengthHeader: message.length},
          responseType: ResponseType.bytes,
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
          validateStatus: (_) => true,
          followRedirects: false,
        ),
      );
    } on DioException {
      throw const ServerException(ServerProblem.unreachable);
    }
    switch (response.statusCode) {
      case 200:
        break;
      case 401:
        throw const ServerException(ServerProblem.wrongCode);
      case 409:
        throw const ServerException(ServerProblem.clock);
      default:
        throw const ServerException(ServerProblem.other);
    }
    try {
      return await open(key, response.data!, [
        ...utf8.encode('response'),
        ...message.take(_nonceLength),
      ]);
    } on Object {
      // За цією адресою відповідає щось інше.
      throw const ServerException(ServerProblem.other);
    }
  }

  static Future<Uint8List> seal(
    SecretKey key,
    Map<String, Object?> json,
    List<int> data,
  ) async {
    final box = await _cipher.encrypt(
      gzip.encode(utf8.encode(jsonEncode(json))),
      secretKey: key,
      aad: data,
    );
    return box.concatenation();
  }

  static Future<Map<String, Object?>> open(
    SecretKey key,
    List<int> message,
    List<int> data,
  ) async {
    final box = SecretBox.fromConcatenation(
      message,
      nonceLength: _nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
    );
    final packed = await _cipher.decrypt(box, secretKey: key, aad: data);
    return jsonDecode(utf8.decode(gzip.decode(packed))) as Map<String, Object?>;
  }
}
