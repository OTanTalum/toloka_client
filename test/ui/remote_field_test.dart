import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/ui/common/remote_field.dart';
import 'package:toloka_client/ui/home/home_page.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

class _Account extends FakeAccount {
  _Account(this.id);

  @override
  final String id;
  @override
  String get displayName => id;
}

void main() {
  const up = LogicalKeyboardKey.arrowUp;
  const down = LogicalKeyboardKey.arrowDown;
  const left = LogicalKeyboardKey.arrowLeft;
  const ok = LogicalKeyboardKey.select;

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  T? focused<T extends Widget>() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<T>();

  String? field() => focused<RemoteField>()?.decoration.labelText;

  String? card() {
    final title = find.descendant(
      of: find.byWidget(focused<Card>()!),
      matching: find.textContaining(':'),
    );
    return (title.evaluate().single.widget as Text).data;
  }

  Future<void> type(WidgetTester tester, String text) async {
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText(text);
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, TextInputAction action) async {
    await tester.testTextInput.receiveAction(action);
    await tester.pumpAndSettle();
  }

  /// Відкриває останній пункт меню.
  Future<void> openSettings(WidgetTester tester) async {
    await pumpApp(
      tester,
      size: const Size(960, 540),
      tv: true,
      sources: [_Account('Перше'), _Account('Друге')],
    );
    await press(tester, left);
    for (var i = 0; i < 6; i++) {
      await press(tester, down);
    }
    await press(tester, ok);
  }

  testWidgets('пульт ходить між полями входу без клавіатури', (tester) async {
    await openSettings(tester);
    expect(field(), 'Логін');
    await press(tester, down);
    expect(field(), 'Пароль');
    await press(tester, up);
    expect(field(), 'Логін');
    expect(tester.testTextInput.isVisible, isFalse);
    await press(tester, down);
    await press(tester, down);
    expect(focused<FilledButton>(), isNotNull);
    await press(tester, down);
    expect(field(), 'Логін');
    expect(card(), startsWith('Друге'));
    await press(tester, left);
    expect(find.text('Моє'), findsOneWidget);

    // Удруге розділ уже побудовано.
    await press(tester, up);
    await press(tester, ok);
    await press(tester, left);
    for (var i = 0; i < 6; i++) {
      await press(tester, down);
    }
    await press(tester, ok);
    expect(field(), 'Логін');
    expect(card(), startsWith('Перше'));
  });

  testWidgets('після входу фокус лишається в тій самій картці', (tester) async {
    await openSettings(tester);
    Future<void> login(String password) async {
      await press(tester, ok);
      await type(tester, 'me');
      await submit(tester, TextInputAction.next);
      expect(field(), 'Пароль');
      await type(tester, password);
      await submit(tester, TextInputAction.done);
      expect(tester.testTextInput.isVisible, isFalse);
    }

    await login('bad');
    expect(focused<FilledButton>(), isNotNull);
    expect(card(), 'Перше: логін або пароль не прийнято');
    await press(tester, up);
    await press(tester, up);
    expect(field(), 'Логін');

    await login('ok');
    expect(focused<OutlinedButton>(), isNotNull);
    expect(card(), 'Перше: вхід виконано');

    await press(tester, ok);
    expect(focused<FilledButton>(), isNotNull);
    expect(card(), startsWith('Перше'));
  });

  testWidgets('OK знову показує клавіатуру, закриту кнопкою «Назад»', (
    tester,
  ) async {
    await openSettings(tester);
    await press(tester, ok);
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.hide();
    expect(tester.testTextInput.isVisible, isFalse);
    await press(tester, ok);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('пошук і радник відкривають клавіатуру лише після OK', (
    tester,
  ) async {
    await pumpApp(
      tester,
      size: const Size(960, 540),
      tv: true,
      tmdb: fakeTmdb(),
    );
    for (final tab in [HomeTab.search, HomeTab.advisor]) {
      ProviderScope.containerOf(tester.element(find.byType(HomePage)))
          .read(homeTabProvider.notifier)
          .open(tab);
      await tester.pumpAndSettle();
      // Спершу фокус у меню.
      for (var i = 0; i < 2; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      for (var i = 0; i < 6 && focused<RemoteField>() == null; i++) {
        await press(tester, up);
      }
      expect(focused<RemoteField>(), isNotNull);
      expect(tester.testTextInput.isVisible, isFalse);
      await press(tester, ok);
      await type(tester, 'дюна');
      await submit(tester, TextInputAction.search);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));
    }
  });
}
