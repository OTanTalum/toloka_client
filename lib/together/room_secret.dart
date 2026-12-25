import 'dart:convert';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';

import '../sync/account.dart';

List<int> _hmac(List<int> key, String purpose) =>
    hash.Hmac(hash.sha256, key).convert(utf8.encode(purpose)).bytes;

/// Секрет кімнати: 16 випадкових байтів у посиланні після #.
///
/// Із нього виходить і номер кімнати, і ключ, яким зашифровано назву фільму
/// та імена. Сервер бачить лише номер.
class RoomSecret {
  RoomSecret._(this._bytes)
    : id = encodeBytes(_hmac(_bytes, 'room-id').sublist(0, _length)),
      _box = Box(_hmac(_bytes, 'room-key'));

  factory RoomSecret.random() => RoomSecret._(randomBytes(_length));

  /// null — це не секрет кімнати.
  static RoomSecret? parse(String text) {
    if (!RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(text)) return null;
    try {
      return RoomSecret._(decodeBytes(text));
    } on FormatException {
      return null;
    }
  }

  /// Секрет із посилання, зокрема коли скопійовано все повідомлення.
  static RoomSecret? fromLink(String text) {
    final match = RegExp(
      r'(?:/watch#|kinotoloka://watch/)([A-Za-z0-9_-]{22})(?![A-Za-z0-9_-])',
    ).firstMatch(text);
    return match == null ? null : parse(match[1]!);
  }

  static const _length = 16;

  final List<int> _bytes;
  final String id;
  final Box _box;

  String get text => encodeBytes(_bytes);

  Uri link(Uri server) => server.resolve('/watch').replace(fragment: text);

  /// [purpose] не дає підставити одне зашифроване значення замість іншого.
  Future<String> seal(String purpose, Object? json) => _box.seal(json, purpose);

  /// null — зашифровано не цим ключем або для іншого.
  Future<Object?> open(String purpose, String sealed) =>
      _box.open(sealed, purpose);

  /// Передає секрет тому, хто набрав 6 цифр і надіслав ключ [guest].
  Future<String?> sealFor(String guest) async {
    final List<int> remote;
    try {
      remote = decodeBytes(guest);
    } on FormatException {
      return null;
    }
    if (remote.length != 32) return null;
    final keys = await X25519().newKeyPair();
    final sender = encodeBytes((await keys.extractPublicKey()).bytes);
    final box = await _guestBox(keys, remote, sender: sender, guest: guest);
    return '$sender.${await box.seal(text, 'room')}';
  }
}

Future<Box> _guestBox(
  KeyPair own,
  List<int> remote, {
  required String sender,
  required String guest,
}) async {
  final shared = await X25519().sharedSecretKey(
    keyPair: own,
    remotePublicKey: SimplePublicKey(remote, type: KeyPairType.x25519),
  );
  return Box(
    _hmac(await shared.extractBytes(), 'kinotoloka-room|$sender|$guest'),
  );
}

/// Тимчасовий ключ того, хто приходить за 6 цифрами.
class GuestKey {
  GuestKey._(this._keys, this.text);

  static Future<GuestKey> create() async {
    final keys = await X25519().newKeyPair();
    return GuestKey._(keys, encodeBytes((await keys.extractPublicKey()).bytes));
  }

  final SimpleKeyPair _keys;
  final String text;

  /// Секрет кімнати [id] з відповіді когось із присутніх; null — не для нас.
  Future<RoomSecret?> open(String answer, {required String id}) async {
    try {
      final [sender, sealed] = answer.split('.');
      final box = await _guestBox(
        _keys,
        decodeBytes(sender),
        sender: sender,
        guest: text,
      );
      final secret = RoomSecret.parse(await box.open(sealed, 'room') as String);
      return secret?.id == id ? secret : null;
    } on Object {
      return null;
    }
  }
}
