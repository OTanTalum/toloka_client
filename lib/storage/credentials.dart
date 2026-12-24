import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class TokenStore {
  Future<String?> read();

  /// null видаляє ключ.
  Future<void> write(String? token);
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
