import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/log.dart';
import 'package:toloka_client/ui/home/home_page.dart';

import 'pump_app.dart';

void main() {
  for (final (size, tv) in [
    (const Size(320, 568), false),
    (const Size(960, 540), true),
  ]) {
    testWidgets('журнал копіюється й очищується, $size', (tester) async {
      appLog.clear();
      addTearDown(appLog.clear);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await pumpApp(tester, size: size, tv: tv);
      appLog
        ..add('Плеєр', 'файл пошкоджено')
        ..add('Рушій', 'зупинився');
      if (tv) {
        // На телевізорі згорнуте меню має лише значки.
        await tester.tap(find.byIcon(HomeTab.settings.icon));
        await tester.pumpAndSettle();
      } else {
        await openTab(tester, 'Налаштування');
      }
      await tester.scrollUntilVisible(
        find.text('Журнал помилок'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Журнал помилок'));
      await tester.pumpAndSettle();
      if (tv) {
        // Фокус одразу на найновішому записі.
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(copied, contains('зупинився'));
        expect(copied, isNot(contains('пошкоджено')));
      }
      await tester.tap(find.byTooltip('Копіювати все'));
      await tester.pumpAndSettle();
      expect(copied, startsWith('TolokaClient'));
      expect(copied, contains('пошкоджено'));
      await tester.tap(find.byTooltip('Очистити журнал'));
      await tester.pumpAndSettle();
      expect(find.text('Помилок не було'), findsOneWidget);
      expect(appLog.entries, isEmpty);
    });
  }
}
