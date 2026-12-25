import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/sync/account.dart';
import 'package:toloka_client/sync/server_address.dart';
import 'package:toloka_client/sync/server_client.dart';

void main() {
  final account = Account(secret: List.filled(32, 1), device: 'ab' * 16);

  test('номер акаунта той самий, що й у сервера', () async {
    final client = ServerClient(Dio(), Uri.parse('http://a.test'), account);
    final headers = await client.headers('GET', '/v2/devices?x=1', '');
    // Обчислено кодом на Go. Інше значення відрізало б людей від акаунтів.
    expect(headers['X-Account'], 'K5OT7TvFq4uTyUuv-6Bp-jILJhGyBLsoKLmXcVrGaYI');
    final text = [
      'kinotoloka-2',
      'GET',
      '/v2/devices',
      headers['X-Account'],
      account.device,
      headers['X-Time'],
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    ].join('\n');
    expect(
      await Ed25519().verify(
        text.codeUnits,
        signature: Signature(
          decodeBytes(headers['X-Signature']!),
          publicKey: SimplePublicKey(
            decodeBytes(headers['X-Account']!),
            type: KeyPairType.ed25519,
          ),
        ),
      ),
      isTrue,
    );
  });

  test('акаунт зберігається, а новий пристрій має свій номер', () {
    final copy = Account.fromJson(account.toJson())!;
    expect(copy.secret, account.secret);
    expect(copy.device, account.device);
    final other = Account.create(account.secret);
    expect(other.secret, account.secret);
    expect(other.device, hasLength(32));
    expect(other.device, isNot(account.device));
    expect(Account.create().secret, isNot(Account.create().secret));
  });

  test('запечатане не читається іншим ключем чи в іншому місці', () async {
    final box = Box(account.derive('records'));
    final sealed = await box.seal({'назва': 'Дюна'}, 'a');
    expect(await box.open(sealed, 'a'), {'назва': 'Дюна'});
    expect(await box.open(sealed, 'b'), isNull);
    expect(await Box(account.derive('ids')).open(sealed, 'a'), isNull);
    expect(await box.open('сміття', 'a'), isNull);
  });

  test('адреса сервера', () {
    expect(ServerAddress.parse('http://a.test:8787')?.port, 8787);
    for (final text in [null, '', 'a.test', 'ftp://a.test']) {
      expect(ServerAddress.parse(text), isNull, reason: text);
    }
  });
}
