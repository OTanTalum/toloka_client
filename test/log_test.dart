import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/log.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/release_source.dart';

void main() {
  late File file;

  setUp(() {
    final directory = Directory.systemTemp.createTempSync('toloka_log');
    addTearDown(() => directory.deleteSync(recursive: true));
    file = File('${directory.path}/errors.log');
  });

  test('записи переживають перезапуск, найновіший перший', () {
    AppLog()
      ..attach(file)
      ..add('Плеєр', 'перша\nу два рядки')
      ..add('Рушій', 'друга');
    final next = AppLog()
      // Помилка могла статися ще до відкриття файлу.
      ..add('Застосунок', 'третя')
      ..attach(file);
    expect(next.entries, [
      endsWith('Застосунок: третя'),
      endsWith('Рушій: друга'),
      endsWith('Плеєр: перша\nу два рядки'),
    ]);
    next.clear();
    expect((AppLog()..attach(file)).entries, isEmpty);
  });

  test('однакові поспіль не повторюються, а розмір обмежено', () {
    final log = AppLog()..attach(file);
    for (var i = 0; i < 10; i++) {
      log.add('Рушій', 'closed');
    }
    expect(log.entries, hasLength(1));
    for (var i = 0; i < 1000; i++) {
      log.add('Рушій', '$i ${'x' * 5000}');
    }
    expect(log.entries.length, lessThanOrEqualTo(300));
    expect(log.entries.first, contains('Рушій: 999 '));
    expect(file.lengthSync(), lessThan(300 * 1000));
    expect((AppLog()..attach(file)).entries, log.entries);
  });

  test('ключі, cookies та ім’я користувача не потрапляють у журнал', () {
    final log = AppLog();
    final home =
        Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME']!;
    for (final secret in [
      'magnet:?xt=urn:btih:abc&tr=https://t.test/SECRET',
      'GET https://api.themoviedb.org/3/movie/1?api_key=SECRET failed',
      'tracker https://t.test/announce/SECRET timed out',
      'udp://t.test/announce?passkey=SECRET',
      'headers: {Cookie: session=SECRET; id=SECRET}',
    ]) {
      log.add('Тест', secret, StackTrace.fromString('at $secret'));
    }
    log.add('Тест', 'немає файлу $home/films/a.mkv');
    expect(log.entries.join(), isNot(contains('SECRET')));
    expect(log.entries.first, endsWith('немає файлу ~/films/a.mkv'));
    expect(log.entries.join(), contains('themoviedb.org/3/movie/1?… failed'));
  });

  test('збій провайдера записується, очікуваний збій мережі — ні', () async {
    appLog.clear();
    addTearDown(appLog.clear);
    final broken = FutureProvider<int>(
      (_) async => throw StateError('зламано'),
    );
    final offline = FutureProvider<int>(
      (_) async => throw const SourceException(SourceStatus.offline),
    );
    final dependent = FutureProvider<int>((ref) => ref.watch(broken.future));
    final container = ProviderContainer(
      observers: const [LogObserver()],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    for (final provider in [offline, dependent]) {
      container.listen(provider, (_, _) {});
      await expectLater(container.read(provider.future), throwsA(anything));
    }
    expect(appLog.entries.last, contains('Дані: Bad state: зламано'));
    expect(appLog.entries.join(), isNot(contains('offline')));
  });
}
