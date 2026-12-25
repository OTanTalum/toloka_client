import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';

/// Анонімний акаунт: випадковий ключ, спільний для всіх пристроїв людини.
/// Застосунок створює його сам.
class Account {
  const Account({required this.secret, required this.device});

  /// Новий акаунт або, із [secret], ще один пристрій наявного. Номер пристрою
  /// щоразу інший: від'єднаний назад не приймуть.
  factory Account.create([List<int>? secret]) => Account(
    secret: secret ?? randomBytes(secretLength),
    device: _hex(randomBytes(16)),
  );

  static const secretLength = 32;

  final List<int> secret;

  /// Номер цього пристрою.
  final String device;

  static Account? fromJson(Object? json) => switch (json) {
    {'secret': final String secret, 'device': final String device} => Account(
      secret: base64.decode(secret),
      device: device,
    ),
    _ => null,
  };

  Map<String, Object?> toJson() => {
    'secret': base64.encode(secret),
    'device': device,
  };

  /// Окремий ключ для кожного призначення.
  List<int> derive(String purpose) =>
      hash.Hmac(hash.sha256, secret).convert(utf8.encode(purpose)).bytes;
}

final _random = Random.secure();

List<int> randomBytes(int length) => [
  for (var i = 0; i < length; i++) _random.nextInt(256),
];

String _hex(List<int> bytes) =>
    [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

String encodeBytes(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

List<int> decodeBytes(String text) =>
    base64Url.decode(base64Url.normalize(text));

/// Запечатує дані так, що прочитати чи змінити їх може лише власник ключа.
///
/// Формат: nonce (12 байтів), AES-256-GCM від gzip від JSON. [context] має
/// збігатися під час читання: запечатане для одного місця не підійде до іншого.
class Box {
  Box(List<int> key) : _key = SecretKey(key);

  static const _nonceLength = 12;
  static final _cipher = AesGcm.with256bits();

  final SecretKey _key;

  Future<String> seal(Object? json, String context) async => encodeBytes(
    (await _cipher.encrypt(
      gzip.encode(utf8.encode(jsonEncode(json))),
      secretKey: _key,
      aad: utf8.encode(context),
    )).concatenation(),
  );

  /// null — запечатано іншим ключем або змінено дорогою.
  Future<Object?> open(String text, String context) async {
    try {
      final packed = await _cipher.decrypt(
        SecretBox.fromConcatenation(
          decodeBytes(text.trim()),
          nonceLength: _nonceLength,
          macLength: _cipher.macAlgorithm.macLength,
        ),
        secretKey: _key,
        aad: utf8.encode(context),
      );
      return jsonDecode(utf8.decode(gzip.decode(packed)));
    } on Object {
      return null;
    }
  }
}
