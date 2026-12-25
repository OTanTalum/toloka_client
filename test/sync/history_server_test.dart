import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/sync/history_server.dart';

const _code = '12345678901234567890';

void main() {
  String? url(String address) =>
      ServerAccess.parse(address, _code)?.url.toString();

  test('порт і протокол додаються самі', () {
    expect(url(' 192.168.1.10 '), 'http://192.168.1.10:8787');
    expect(url('192.168.1.10:9000'), 'http://192.168.1.10:9000');
    expect(url('http://home.example'), 'http://home.example:8787');
    expect(url('home.example:80'), 'http://home.example');
    expect(url('https://home.example/kino'), 'https://home.example/kino');
  });

  test('помилкова адреса й короткий код не приймаються', () {
    for (final address in [
      '',
      'дві частини',
      'ftp://home.example',
      'http://',
    ]) {
      expect(url(address), isNull, reason: address);
    }
    expect(ServerAccess.parse('home', '1234'), isNull);
    expect(ServerAccess.parse('home', '1234 5678-9012 3456 7890')!.code, _code);
  });

  test('доступ відновлюється зі сховища', () {
    final access = ServerAccess.parse('home', _code)!;
    final copy = ServerAccess.fromJson(access.toJson())!;
    expect((copy.url, copy.code), (access.url, access.code));
  });

  test('повідомлення сервера читається лише з тим самим кодом', () async {
    // Зашифровано сервером, тобто кодом на Go.
    final message = base64.decode(
      'cwPnpURenRQTRqt935WcXRp5lURXPVsX9nETvYs1enZ5507C5QJz36+fV4+ni5sNvbTg/TqmUOC2Ga0hj3umhzBXHA==',
    );
    SecretKey key(String code) =>
        SecretKey(sha256.convert(utf8.encode('kinotoloka-sync-1:$code')).bytes);
    final data = utf8.encode('request');
    expect(await HistoryServer.open(key(_code), message, data), {
      'revision': 7,
    });
    await expectLater(
      HistoryServer.open(key('0'), message, data),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });
}
