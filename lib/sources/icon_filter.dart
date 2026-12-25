import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:dio/dio.dart';

import 'release_source.dart';

/// Кадр не буває вужчим за мініатюру й витягнутим, як плашка з написом.
bool isIconSize(int width, int height) => width < 150 || width > height * 3;

/// Відкидає значки студій і якості, які автори роздач вставляють в опис поруч
/// зі скріншотами. Адреса їх не видає, тому перевіряється розмір зображення.
class IconFilter {
  const IconFilter(this._dio, {this.timeout = const Duration(seconds: 5)});

  /// Значки легкі, тож важчий файл не завантажується.
  static const _maxBytes = 64 * 1024;

  final Dio _dio;
  final Duration timeout;

  Future<List<Screenshot>> withoutIcons(
    List<Screenshot> images, {
    required CancelSignal cancel,
  }) async {
    final icons = await Future.wait([
      for (final image in images) _isIcon(image.thumbnail, cancel),
    ]);
    return [
      for (final (i, image) in images.indexed)
        if (!icons[i]) image,
    ];
  }

  /// Після збою зображення лишається: справжній кадр втрачати гірше.
  Future<bool> _isIcon(Uri url, CancelSignal cancel) async {
    final token = CancelToken();
    cancel.whenCancelled.then((_) => token.cancel());
    final timer = Timer(timeout, token.cancel);
    try {
      final bytes = await _smallFile(url, token);
      return bytes != null && await _hasIconSize(bytes);
    } on Exception {
      return false;
    } finally {
      timer.cancel();
      // Обриває завантаження файлу, який виявився завеликим.
      token.cancel();
    }
  }

  /// null — файл завеликий для значка.
  Future<Uint8List?> _smallFile(Uri url, CancelToken token) async {
    final response = await _dio.getUri<ResponseBody>(
      url,
      cancelToken: token,
      options: Options(responseType: ResponseType.stream),
    );
    final length = int.tryParse(
      response.headers.value(Headers.contentLengthHeader) ?? '',
    );
    if (length != null && length > _maxBytes) return null;
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.data!.stream) {
      bytes.add(part);
      if (bytes.length > _maxBytes) return null;
    }
    return bytes.takeBytes();
  }

  Future<bool> _hasIconSize(Uint8List bytes) async {
    final buffer = await ImmutableBuffer.fromUint8List(bytes);
    try {
      final image = await ImageDescriptor.encoded(buffer);
      final icon = isIconSize(image.width, image.height);
      image.dispose();
      return icon;
    } finally {
      buffer.dispose();
    }
  }
}
