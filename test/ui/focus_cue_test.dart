import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/ui/common/theme.dart';
import 'package:toloka_client/ui/home/home_page.dart';

import 'pump_app.dart';

const _tvSize = Size(960, 540);

/// Чи є під [target] або навколо нього біле тло фокуса.
bool _white(WidgetTester tester, Finder target) =>
    [
      ...tester.widgetList<DecoratedBox>(
        find.ancestor(of: target, matching: find.byType(DecoratedBox)),
      ),
      ...tester.widgetList<DecoratedBox>(
        find.descendant(of: target, matching: find.byType(DecoratedBox)),
      ),
    ].any(
      (box) => switch (box.decoration) {
        BoxDecoration(:final color) => color == AppColors.focus,
        ShapeDecoration(:final color) => color == AppColors.focus,
        _ => false,
      },
    );

Color? _chipColor(WidgetTester tester, String label) => tester
    .widgetList<Ink>(
      find.descendant(
        of: find.widgetWithText(RawChip, label),
        matching: find.byType(Ink),
      ),
    )
    .map((ink) => (ink.decoration as ShapeDecoration?)?.color)
    .first;

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('у меню телевізора пункт під пультом білий, а поточний — ні', (
    tester,
  ) async {
    await pumpApp(tester, tv: true, size: _tvSize);
    await _press(tester, LogicalKeyboardKey.arrowLeft);

    final focused = [
      for (final tab in HomeTab.values)
        if (_white(tester, find.text(tab.label))) tab,
    ];
    expect(focused, hasLength(1));
    expect(focused, isNot(contains(HomeTab.home)));

    while (!_white(tester, find.text(HomeTab.home.label))) {
      await _press(tester, LogicalKeyboardKey.arrowUp);
    }
    expect(_white(tester, find.text(focused.single.label)), isFalse);
  });

  testWidgets('на телевізорі фокус видно ще до першого натискання', (
    tester,
  ) async {
    await pumpApp(tester, tv: true, size: _tvSize);
    expect(_white(tester, find.text('Дивитися')), isTrue);
    expect(_white(tester, find.text('Докладніше')), isFalse);

    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_white(tester, find.text('Дивитися')), isFalse);
    expect(_white(tester, find.text('Докладніше')), isTrue);
  });

  testWidgets('на комп’ютері клік не лишає вигляду фокуса, клавіші лишають', (
    tester,
  ) async {
    await pumpApp(tester, desktop: true, size: const Size(1100, 700));
    await search(tester, 'дюна');
    await tester.tap(find.text('Фільтри'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(_chipColor(tester, 'Фільтри'), AppColors.surfaceHigh);

    await _press(tester, LogicalKeyboardKey.tab);
    expect(_chipColor(tester, 'За якістю'), AppColors.focus);
  });

  testWidgets('у меню комп’ютера видно пункт під клавіатурою', (tester) async {
    await pumpApp(tester, desktop: true, size: const Size(1100, 700));
    Finder icon(HomeTab tab) =>
        find.byWidgetPredicate((w) => w is TabIcon && w.tab == tab);
    expect(_white(tester, icon(HomeTab.search)), isFalse);

    Focus.of(tester.element(icon(HomeTab.search))).requestFocus();
    await _press(tester, LogicalKeyboardKey.shiftLeft);
    await _press(tester, LogicalKeyboardKey.tab);
    expect(_white(tester, icon(HomeTab.advisor)), isTrue);
    expect(_white(tester, icon(HomeTab.home)), isFalse);
  });
}
