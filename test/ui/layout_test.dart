import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/ui/common/theme.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/home/home_page.dart';
import 'package:toloka_client/ui/home/start_page.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import 'pump_app.dart';

void main() {
  // Стандартний шрифт тестів значно ширший за справжній.
  setUpAll(
    () => (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load(),
  );

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(360, 740), 1.6),
    (Size(640, 320), 1.3),
    (Size(832, 384), 1.0),
    (Size(620, 860), 1.0),
    (Size(800, 1280), 1.0),
    (Size(1280, 800), 1.3),
    (Size(1920, 1080), 1.0),
  ]) {
    testWidgets('екрани вміщуються: $size, шрифт $scale', (tester) async {
      await pumpApp(
        tester,
        size: size,
        textScale: scale,
        sources: [const FakeScreenshots()],
      );
      // Кнопку банера видно без прокручування.
      final watch = find.descendant(
        of: find.byType(HomeBanner),
        matching: find.text('Дивитися'),
      );
      expect(tester.getRect(watch).bottom, lessThan(size.height));
      // Підписи меню не переносяться на другий рядок.
      double height(HomeTab tab) => tester
          .getSize(
            find.text(
              size.width < TileMetrics.tabletWidth ? tab.shortLabel : tab.label,
            ),
          )
          .height;
      for (final tab in HomeTab.values) {
        expect(height(tab), height(HomeTab.library), reason: tab.label);
      }

      await search(tester, 'дюна');
      await tester.ensureVisible(find.byType(PosterTile).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PosterTile).first);
      await tester.pumpAndSettle();
      expect(find.byType(TitlePage), findsOne);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await openTab(tester, 'Моє');
      await openTab(tester, 'Налаштування');
    });
  }

  testWidgets('на малому планшеті три плитки в ряд', (tester) async {
    await pumpApp(tester, size: const Size(620, 860));
    await search(tester, 'дюна');
    final top = tester.getRect(find.byType(PosterTile).first).top;
    final row = find
        .byType(PosterTile)
        .evaluate()
        .where((e) => tester.getRect(find.byWidget(e.widget)).top == top);
    expect(row, hasLength(3));
  });
}
