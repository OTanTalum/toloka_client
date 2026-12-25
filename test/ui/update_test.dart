import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/update/updater.dart';

import 'pump_app.dart';

class _Updater implements Updater {
  _Updater({this.version = '1.2.0', this.error});

  final String? version;
  final SourceStatus? error;
  final downloaded = Completer<File>();
  int installed = 0;

  @override
  Future<Update?> check(String current) async {
    if (error case final status?) throw SourceException(status);
    return version == null
        ? null
        : (version: version!, name: 'a', url: Uri(), sha256: '');
  }

  @override
  Future<File> download(
    Update update, {
    void Function(double progress)? onProgress,
  }) {
    onProgress?.call(0.5);
    return downloaded.future;
  }

  @override
  Future<void> install(File file) async => installed++;
  @override
  Future<void> clear() async {}
}

void main() {
  Future<void> open(WidgetTester tester, List<Override> overrides) async {
    await pumpApp(
      tester,
      overrides: [
        appVersionProvider.overrideWith((ref) => '1.1.0'),
        ...overrides,
      ],
    );
    await openTab(tester, 'Налаштування');
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    // Смуга без відомого поступу крутиться без кінця.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('нова версія качається й одразу встановлюється', (tester) async {
    final updater = _Updater();
    await open(tester, [updaterProvider.overrideWithValue(updater)]);
    expect(find.text('Версія 1.1.0'), findsOneWidget);
    await tap(tester, 'Оновити застосунок');
    expect(find.text('Завантажуємо версію 1.2.0…'), findsOneWidget);
    updater.downloaded.complete(File('a'));
    await tester.pumpAndSettle();
    expect(updater.installed, 1);
  });

  testWidgets('встановлення не перериває інший екран', (tester) async {
    final updater = _Updater();
    await open(tester, [updaterProvider.overrideWithValue(updater)]);
    await tap(tester, 'Оновити застосунок');
    await tester.tap(find.text('Головна'));
    await tester.pump(const Duration(milliseconds: 300));
    updater.downloaded.complete(File('a'));
    await tester.pumpAndSettle();
    expect(updater.installed, 0);

    await openTab(tester, 'Налаштування');
    expect(find.textContaining('Натисніть, щоб установити'), findsOneWidget);
    await tap(tester, 'Оновити застосунок');
    expect(updater.installed, 1);
  });

  testWidgets('найновіша версія та збій', (tester) async {
    await open(tester, [
      updaterProvider.overrideWithValue(_Updater(version: null)),
    ]);
    await tap(tester, 'Оновити застосунок');
    expect(find.text('Версія 1.1.0 найновіша'), findsOneWidget);

    await open(tester, [
      updaterProvider.overrideWithValue(_Updater(error: SourceStatus.offline)),
    ]);
    await tap(tester, 'Оновити застосунок');
    expect(find.text('Не вдалося оновити: немає підключення'), findsOneWidget);
  });
}
