import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/ui/advisor/random_page.dart';
import 'package:toloka_client/ui/providers.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

Future<void> open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  bool tv = false,
}) async {
  await pumpApp(
    tester,
    size: size,
    textScale: textScale,
    tv: tv,
    tmdb: fakeTmdb(),
  );
  await tester.tap(
    tv ? find.byIcon(Icons.casino_outlined) : find.text('Рандом'),
  );
  await tester.pumpAndSettle();
}

/// Черга трекера робить паузу між запитами.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('без вибору випадає фільм, який роздають, і відкривається', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Здивуй мене'));
    await settle(tester);
    // «Вонки» на трекері немає, лишаються обидві «Дюни».
    expect(find.textContaining('Дюна'), findsWidgets);
    expect(find.textContaining('Роздають: '), findsOneWidget);
    expect(find.text('Інший варіант'), findsOneWidget);

    await tester.tap(find.text('Відкрити'));
    await settle(tester);
    expect(find.byType(TitlePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('Роздають: '), findsOneWidget);
  });

  testWidgets('зміна вибору прибирає попередній результат', (tester) async {
    await open(tester);
    await tester.tap(find.text('Здивуй мене'));
    await settle(tester);
    await tester.ensureVisible(find.text('Замислитися'));
    await tester.tap(find.text('Замислитися'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Роздають: '), findsNothing);
    expect(find.text('Вибрати навмання'), findsOneWidget);
    await tester.tap(find.text('Будь-який'));
    await tester.pumpAndSettle();
    expect(find.text('Здивуй мене'), findsOneWidget);
  });

  testWidgets('без каталогу настрою немає, вибір із новинок', (tester) async {
    await pumpApp(tester, overrides: [tmdbProvider.overrideWithValue(null)]);
    await tester.tap(find.text('Рандом'));
    await tester.pumpAndSettle();
    expect(find.text('Настрій'), findsNothing);
    await tester.tap(find.text('Серіали').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Вибрати навмання'));
    await settle(tester);
    expect(find.text('Чорнобиль'), findsWidgets);
    expect(find.text('Роздають: 38'), findsOneWidget);
  });

  testWidgets('без входу пояснює, що робити', (tester) async {
    final site = FakeAccount()..signedIn = true;
    await pumpApp(tester, tmdb: fakeTmdb(), sources: [site]);
    await tester.tap(find.text('Рандом'));
    await tester.pumpAndSettle();
    site.signedIn = false;
    await tester.tap(find.text('Здивуй мене'));
    await settle(tester);
    expect(find.textContaining('увійдіть у трекер'), findsOneWidget);
  });

  testWidgets('пульт: кнопка у фокусі, далі картка', (tester) async {
    await open(tester, tv: true, size: const Size(960, 540));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.textContaining('Роздають: '), findsOneWidget);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }

    await press(LogicalKeyboardKey.arrowRight);
    // Ліворуч — знову кнопка вибору, і вона шукає далі.
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.select);
    expect(find.byType(TitlePage), findsNothing);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.select);
    expect(find.byType(TitlePage), findsOneWidget);
  });

  for (final (name, size) in [
    ('телефон 320', const Size(320, 640)),
    ('телефон боком', const Size(740, 360)),
    ('планшет', const Size(1280, 800)),
  ]) {
    testWidgets('великий шрифт вміщується: $name', (tester) async {
      await open(tester, size: size, textScale: 1.5);
      expect(find.byType(RandomPage), findsOneWidget);
      await tester.ensureVisible(find.text('Здивуй мене'));
      await tester.tap(find.text('Здивуй мене'));
      await settle(tester);
      expect(find.textContaining('Роздають: '), findsOneWidget);
    });
  }
}
