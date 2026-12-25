import 'dart:convert';

import 'package:dio/dio.dart';

/// Адреса сервера з файла в репозиторії: коли вона зміниться, оновлювати
/// застосунок не доведеться.
class ServerAddress {
  const ServerAddress(this._dio);

  static final _file = Uri.https(
    'raw.githubusercontent.com',
    '/OTanTalum/toloka_client/main/config/server.json',
  );

  final Dio _dio;

  /// Порожній рядок — сервера немає. null — файл не вдалося прочитати.
  Future<String?> fetch() async {
    try {
      final response = await _dio.getUri<String>(
        _file,
        options: Options(
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
      return switch (jsonDecode(response.data!)) {
        {'url': final String url} => url.trim(),
        _ => null,
      };
    } on DioException {
      return null;
    } on FormatException {
      return null;
    }
  }

  static Uri? parse(String? text) {
    final url = Uri.tryParse(text ?? '');
    return url != null &&
            url.host.isNotEmpty &&
            (url.isScheme('http') || url.isScheme('https'))
        ? url
        : null;
  }
}
