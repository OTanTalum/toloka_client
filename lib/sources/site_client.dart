import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../search/models.dart';
import '../storage/cookie_session.dart';
import '../torrent/torrent_data.dart';
import 'release_source.dart';
import 'source_http.dart';

/// Запити до одного сайту із сесією користувача.
class SiteClient {
  SiteClient(this._dio, this._session, this.base);

  static final _userAgent =
      'toloka_client/1.0 (${switch (Platform.operatingSystem) {
        'windows' => 'Windows',
        'linux' => 'Linux',
        _ => 'Android',
      }})';

  final Dio _dio;
  final CookieSession _session;
  final Uri base;

  Future<void> clearSession() => _session.clear();

  /// HTML сторінки. Без збереженої сесії одразу повідомляє, що потрібен вхід.
  Future<String> page(
    Uri relative,
    CancelSignal cancel, {
    Map<String, String>? form,
  }) async {
    if (await _session.header() == null) {
      throw const SourceException(SourceStatus.authRequired);
    }
    final response = await request(relative, cancel, form: form);
    final body = responseText(response);
    if (body.contains('<title>Just a moment')) {
      throw const SourceException(SourceStatus.blocked);
    }
    ensureSuccess(response);
    return body;
  }

  Future<TorrentData> torrent(Uri url, CancelSignal cancel) async {
    if (url.isScheme('magnet')) return MagnetData(url);
    final response = await request(url, cancel);
    ensureSuccess(response);
    return parseTorrent(response);
  }

  Future<Response<Uint8List>> request(
    Uri relative,
    CancelSignal cancel, {
    Map<String, String>? form,
  }) async {
    final uri = base.resolveUri(relative);
    // Cookies і пароль не мають потрапити на інший сайт.
    if (uri.origin != base.origin) {
      throw const SourceException(SourceStatus.parseError);
    }
    final response = await sourceRequest(
      _dio,
      uri,
      headers: {'User-Agent': _userAgent, 'Cookie': ?await _session.header()},
      form: form,
      cancel: cancel,
    );
    final updated = response.headers['set-cookie'];
    if (updated != null) await _session.update(updated);
    return response;
  }
}
