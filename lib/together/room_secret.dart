import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';

/// Секрет кімнати: 16 випадкових байтів у посиланні після #.
///
/// Із нього виходить і номер кімнати, і ключ, яким зашифровано назву фільму
/// та імена. Сервер бачить лише номер.
class RoomSecret {
  RoomSecret._(this._bytes)
    : id = _text(
        sha256
            .convert([...utf8.encode('$_label:id'), ..._bytes])
            .bytes
            .take(16),
      ),
      _key = SecretKey(
        sha256.convert([...utf8.encode('$_label:key'), ..._bytes]).bytes,
      );

  factory RoomSecret.random() {
    final random = Random.secure();
    return RoomSecret._([
      for (var i = 0; i < _length; i++) random.nextInt(256),
    ]);
  }

  /// null — це не секрет кімнати.
  static RoomSecret? parse(String text) {
    if (!RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(text)) return null;
    try {
      return RoomSecret._(_bytesOf(text));
    } on FormatException {
      return null;
    }
  }

  /// Секрет із посилання, яке надіслали в месенджері.
  static RoomSecret? fromLink(String text) {
    final match = RegExp(
      r'(?:/watch#|kinotoloka://watch/)([A-Za-z0-9_-]{22})(?![A-Za-z0-9_-])',
    ).firstMatch(text);
    return match == null ? null : parse(match[1]!);
  }

  static const _length = 16;
  static const _label = 'kinotoloka-room-1';
  static final _cipher = AesGcm.with256bits();
  static final _exchange = X25519();

  final List<int> _bytes;
  final String id;
  final SecretKey _key;

  String get text => _text(_bytes);

  Uri link(Uri server) => server.replace(
    path: '${server.path.replaceFirst(RegExp(r'/+$'), '')}/watch',
    fragment: text,
  );

  /// [purpose] не дає підставити одне зашифроване значення замість іншого.
  Future<String> seal(String purpose, Object? json) =>
      _seal(_key, gzip.encode(utf8.encode(jsonEncode(json))), purpose);

  /// null — зашифровано не цим ключем або для іншого.
  Future<Object?> open(String purpose, String sealed) async {
    final plain = await _open(_key, sealed, purpose);
    if (plain == null) return null;
    try {
      return jsonDecode(utf8.decode(gzip.decode(plain)));
    } on FormatException {
      return null;
    }
  }

  /// Передає секрет тому, хто набрав 6 цифр і надіслав ключ [guest].
  Future<String?> sealFor(String guest) async {
    final Uint8List remote;
    try {
      remote = _bytesOf(guest);
    } on FormatException {
      return null;
    }
    if (remote.length != 32) return null;
    final own = await _exchange.newKeyPair();
    final ownPublic = (await own.extractPublicKey()).bytes;
    final key = await _shared(own, remote, sender: ownPublic, guest: remote);
    return '${_text(ownPublic)}.${await _seal(key, _bytes, 'secret')}';
  }

  static Future<SecretKey> _shared(
    KeyPair own,
    List<int> remote, {
    required List<int> sender,
    required List<int> guest,
  }) async {
    final shared = await _exchange.sharedSecretKey(
      keyPair: own,
      remotePublicKey: SimplePublicKey(remote, type: KeyPairType.x25519),
    );
    return SecretKey(
      sha256.convert([
        ...utf8.encode('$_label:guest'),
        ...await shared.extractBytes(),
        ...sender,
        ...guest,
      ]).bytes,
    );
  }

  static Future<String> _seal(
    SecretKey key,
    List<int> plain,
    String purpose,
  ) async => _text(
    (await _cipher.encrypt(
      plain,
      secretKey: key,
      aad: utf8.encode(purpose),
    )).concatenation(),
  );

  static Future<List<int>?> _open(
    SecretKey key,
    String sealed,
    String purpose,
  ) async {
    try {
      return await _cipher.decrypt(
        SecretBox.fromConcatenation(
          _bytesOf(sealed),
          nonceLength: _cipher.nonceLength,
          macLength: _cipher.macAlgorithm.macLength,
        ),
        secretKey: key,
        aad: utf8.encode(purpose),
      );
    } on SecretBoxAuthenticationError {
      return null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static String _text(Iterable<int> bytes) =>
      base64Url.encode([...bytes]).replaceAll('=', '');

  static Uint8List _bytesOf(String text) =>
      base64Url.decode(base64Url.normalize(text));
}

/// Тимчасовий ключ того, хто приходить за 6 цифрами.
class GuestKey {
  GuestKey._(this._pair, this._public);

  static Future<GuestKey> create() async {
    final pair = await RoomSecret._exchange.newKeyPair();
    return GuestKey._(pair, (await pair.extractPublicKey()).bytes);
  }

  final SimpleKeyPair _pair;
  final List<int> _public;

  String get text => RoomSecret._text(_public);

  /// Секрет кімнати [id] з відповіді когось із присутніх; null — не для нас.
  Future<RoomSecret?> open(String box, {required String id}) async {
    final parts = box.split('.');
    if (parts.length != 2) return null;
    final Uint8List sender;
    try {
      sender = RoomSecret._bytesOf(parts.first);
    } on FormatException {
      return null;
    }
    if (sender.length != 32) return null;
    final key = await RoomSecret._shared(
      _pair,
      sender,
      sender: sender,
      guest: _public,
    );
    final bytes = await RoomSecret._open(key, parts.last, 'secret');
    if (bytes == null || bytes.length != RoomSecret._length) return null;
    final secret = RoomSecret._(bytes);
    return secret.id == id ? secret : null;
  }
}
