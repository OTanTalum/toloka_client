import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class TokenStore {
  Future<String?> read();

  /// null видаляє ключ.
  Future<void> write(String? token);
}

/// Ключ TMDB, збережений на пристрої. Коли його ще немає, запам'ятовує
/// [bundled]: у публічних оновленнях ключа не буде.
Future<String> loadTmdbKey(TokenStore store, {required String bundled}) async {
  try {
    final saved = await store.read();
    if (saved != null) return saved;
    if (bundled.isNotEmpty) await store.write(bundled);
  } on PlatformException catch (e) {
    debugPrint('TMDB key: $e');
  }
  return bundled;
}

/// Шифроване сховище; ключ шифрування зберігає Android Keystore, а на Windows —
/// обліковий запис користувача (DPAPI).
class SecureTokenStore implements TokenStore {
  const SecureTokenStore(this._key);

  static const _storage = FlutterSecureStorage();
  final String _key;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String? token) => token == null
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: token);
}
