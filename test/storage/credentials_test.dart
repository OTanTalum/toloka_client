import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/storage/cookie_session.dart';
import 'package:toloka_client/storage/credentials.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  test('на Linux без сховища ключів вхід діє до закриття', () async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) => throw PlatformException(code: 'Libsecret error'),
    );
    final session = CookieSession(const SecureTokenStore('toloka'));
    expect(await session.header(), isNull);
    await session.update(['sid=1; path=/']);
    expect(await session.header(), 'sid=1');
  }, testOn: 'linux');
}
