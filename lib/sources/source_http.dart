import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../search/models.dart';
import '../torrent/torrent_data.dart';
import 'release_source.dart';

/// Запит без автоматичних переспрямувань, щоб токен або cookies
/// не потрапили на інший домен. Помилки перетворює на [SourceException].
Future<Response<Uint8List>> sourceRequest(
  Dio dio,
  Uri uri, {
  Map<String, String> headers = const {},
  Map<String, String>? form,
  required CancelSignal cancel,
}) async {
  final token = CancelToken();
  cancel.whenCancelled.then((_) => token.cancel());
  try {
    return await dio.requestUri<Uint8List>(
      uri,
      data: form,
      cancelToken: token,
      options: Options(
        method: form == null ? 'GET' : 'POST',
        contentType: form == null ? null : Headers.formUrlEncodedContentType,
        headers: headers,
        responseType: ResponseType.bytes,
        followRedirects: false,
        validateStatus: (_) => true,
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
  } on DioException catch (e) {
    throw SourceException(switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => SourceStatus.timeout,
      DioExceptionType.connectionError => SourceStatus.offline,
      _ => SourceStatus.failed,
    });
  }
}

/// Перевіряє код відповіді. Переспрямування на сторінку входу означає,
/// що сесія або ключ недійсні.
void ensureSuccess(Response<Object?> response) {
  final code = response.statusCode ?? 0;
  if (code == 200) return;
  final location = response.headers.value('location') ?? '';
  throw SourceException(switch (code) {
    401 => SourceStatus.authRequired,
    >= 300 && < 400 when location.contains('login') =>
      SourceStatus.authRequired,
    403 => SourceStatus.blocked,
    429 => SourceStatus.rateLimited,
    _ => SourceStatus.failed,
  });
}

String responseText(Response<Uint8List> response) =>
    utf8.decode(response.data ?? const [], allowMalformed: true);

/// Сторінка входу або помилки замість файлу теж приходить із кодом 200.
TorrentData parseTorrent(Response<Uint8List> response) {
  try {
    return TorrentFileData.parse(response.data ?? Uint8List(0));
  } on FormatException {
    throw const SourceException(SourceStatus.parseError);
  }
}

/// Повна https-адреса зображення або null, якщо посилання непридатне.
Uri? imageUrl(String? raw, {Uri? base}) {
  final parsed = Uri.tryParse(raw?.trim() ?? '');
  if (parsed == null || parsed.toString().isEmpty) return null;
  var uri = base == null ? parsed : base.resolveUri(parsed);
  if (uri.isScheme('http')) uri = uri.replace(scheme: 'https');
  return uri.isScheme('https') && uri.host.isNotEmpty ? uri : null;
}

/// Розмір на зразок «1.46 GB» або «1,5 GiB» у байтах.
int? parseSize(String text) {
  final match = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*([KMGTКМГТ])([iі]?)[BБ]',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  final unit = match[2]!.toUpperCase();
  final power = 1 + ('KMGT'.contains(unit) ? 'KMGT' : 'КМГТ').indexOf(unit);
  final base = match[3]!.isEmpty ? 1000 : 1024;
  var size = double.parse(match[1]!.replaceAll(',', '.'));
  for (var i = 0; i < power; i++) {
    size *= base;
  }
  return size.round();
}
