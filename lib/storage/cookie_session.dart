import 'dart:convert';

import 'credentials.dart';

/// Cookies одного сайту в зашифрованому сховищі.
class CookieSession {
  CookieSession(this._store);

  final TokenStore _store;
  Future<Map<String, String>>? _loading;

  Future<Map<String, String>> _cookies() => _loading ??= _load();

  Future<Map<String, String>> _load() async {
    final saved = await _store.read();
    return saved == null ? {} : Map<String, String>.from(jsonDecode(saved));
  }

  /// Значення заголовка Cookie або null, якщо cookies немає.
  Future<String?> header() async {
    final cookies = await _cookies();
    if (cookies.isEmpty) return null;
    return [for (final c in cookies.entries) '${c.key}=${c.value}'].join('; ');
  }

  Future<void> update(List<String> setCookie) async {
    final cookies = await _cookies();
    var changed = false;
    for (final line in setCookie) {
      final pair = line.split(';').first;
      final split = pair.indexOf('=');
      if (split <= 0) continue;
      final name = pair.substring(0, split).trim();
      final value = pair.substring(split + 1).trim();
      if (_isExpired(line) || value.isEmpty) {
        changed |= cookies.remove(name) != null;
      } else if (cookies[name] != value) {
        cookies[name] = value;
        changed = true;
      }
    }
    if (changed) await _store.write(jsonEncode(cookies));
  }

  Future<void> clear() async {
    _loading = Future.value({});
    await _store.write(null);
  }

  static bool _isExpired(String line) {
    final maxAge = RegExp(
      r';\s*max-age=(-?\d+)',
      caseSensitive: false,
    ).firstMatch(line);
    return maxAge != null && int.parse(maxAge[1]!) <= 0;
  }
}
