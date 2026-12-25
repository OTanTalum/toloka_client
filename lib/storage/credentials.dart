import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class TokenStore {
  Future<String?> read();

  /// null видаляє ключ.
  Future<void> write(String? token);
}

/// Шифроване сховище; ключ шифрування зберігає Android Keystore, а на Windows —
/// обліковий запис користувача (DPAPI). На Linux це GNOME Keyring або KWallet;
/// без них вхід діє, лише доки застосунок відкрито.
class SecureTokenStore implements TokenStore {
  const SecureTokenStore(this._key);

  static const _storage = FlutterSecureStorage();
  final String _key;

  @override
  Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } on PlatformException {
      if (Platform.isLinux) return null;
      rethrow;
    }
  }

  @override
  Future<void> write(String? token) async {
    try {
      await (token == null
          ? _storage.delete(key: _key)
          : _storage.write(key: _key, value: token));
    } on PlatformException {
      if (!Platform.isLinux) rethrow;
    }
  }
}
