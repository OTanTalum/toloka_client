import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';

import 'account.dart';
import 'server_client.dart';

/// Новий пристрій, який набрав код.
typedef PairingClaim = ({String publicKey, String name});

List<int> _pairingKey(List<int> shared, String sender, String receiver) =>
    hash.Hmac(
      hash.sha256,
      shared,
    ).convert('kinotoloka-pairing|$sender|$receiver'.codeUnits).bytes;

/// Старий пристрій: показує код і віддає ключ акаунта новому. Ключ зашифровано
/// для нового пристрою (X25519), сервер його не бачить.
class PairingOffer {
  const PairingOffer._(this._client, this.code, this.lifetime);

  static Future<PairingOffer> create(ServerClient client) async {
    final {'code': code, 'seconds': seconds} = await client.call(
      'POST',
      '/v2/pairing',
    );
    return PairingOffer._(
      client,
      code! as String,
      Duration(seconds: seconds! as int),
    );
  }

  final ServerClient _client;

  /// Шість цифр.
  final String code;
  final Duration lifetime;

  /// Сторінка для QR-коду. Частина після # на сервер не надсилається.
  Uri get link => _client.url.resolve('/pair').replace(fragment: code);

  /// null — код ще ніхто не набрав.
  Future<PairingClaim?> claim() async =>
      switch ((await _client.call('GET', '/v2/pairing/$code'))['claim']) {
        {'publicKey': final String key, 'name': final String name} => (
          publicKey: key,
          name: name,
        ),
        _ => null,
      };

  Future<void> accept(PairingClaim claim) async {
    final algorithm = X25519();
    final keys = await algorithm.newKeyPair();
    final sender = encodeBytes((await keys.extractPublicKey()).bytes);
    final shared = await algorithm.sharedSecretKey(
      keyPair: keys,
      remotePublicKey: SimplePublicKey(
        decodeBytes(claim.publicKey),
        type: KeyPairType.x25519,
      ),
    );
    final box = Box(
      _pairingKey(await shared.extractBytes(), sender, claim.publicKey),
    );
    final sealed = await box.seal(
      encodeBytes(_client.account.secret),
      'account',
    );
    await _answer(claim, '$sender.$sealed');
  }

  Future<void> refuse(PairingClaim claim) => _answer(claim, '');

  Future<void> _answer(PairingClaim claim, String answer) => _client.call(
    'POST',
    '/v2/pairing/$code/answer',
    body: {'publicKey': claim.publicKey, 'answer': answer},
  );

  Future<void> cancel() => _client.call('DELETE', '/v2/pairing/$code');
}

/// Новий пристрій: набирає код і чекає, доки його підтвердять на старому.
class PairingRequest {
  const PairingRequest._(this._client, this._code, this._keys, this._publicKey);

  static Future<PairingRequest> send(
    ServerClient client,
    String code,
    String deviceName,
  ) async {
    final keys = await X25519().newKeyPair();
    final publicKey = encodeBytes((await keys.extractPublicKey()).bytes);
    await client.callUnsigned(
      'POST',
      '/v2/pairing/$code/claim',
      body: {'publicKey': publicKey, 'name': deviceName},
    );
    return PairingRequest._(client, code, keys, publicKey);
  }

  final ServerClient _client;
  final String _code;
  final SimpleKeyPair _keys;
  final String _publicKey;

  /// Секрет акаунта; null — ще не підтвердили. Відмова — [ServerProblem.taken].
  Future<List<int>?> result() async {
    final response = await _client.callUnsigned(
      'GET',
      '/v2/pairing/$_code/answer?key=$_publicKey',
    );
    final answer = response['answer'] as String?;
    if (answer == null) return null;
    if (answer.isEmpty) throw const ServerException(ServerProblem.taken);
    try {
      final [sender, sealed] = answer.split('.');
      final shared = await X25519().sharedSecretKey(
        keyPair: _keys,
        remotePublicKey: SimplePublicKey(
          decodeBytes(sender),
          type: KeyPairType.x25519,
        ),
      );
      final box = Box(
        _pairingKey(await shared.extractBytes(), sender, _publicKey),
      );
      final secret = decodeBytes(await box.open(sealed, 'account') as String);
      if (secret.length == Account.secretLength) return secret;
    } on Object {
      // Нижче.
    }
    throw const ServerException(ServerProblem.other);
  }
}
