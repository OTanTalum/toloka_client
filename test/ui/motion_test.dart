import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/ui/common/motion.dart';
import 'package:toloka_client/ui/common/poster_image.dart';
import 'package:toloka_client/ui/common/tiles.dart';
import 'package:toloka_client/ui/title/title_page.dart';

import 'pump_app.dart';

void main() {
  Finder poster() => find
      .descendant(
        of: find.byType(TitlePage),
        matching: find.byType(PosterImage),
      )
      .first;

  testWidgets('постер перелітає з плитки на сторінку фільму', (tester) async {
    await pumpApp(tester, size: const Size(400, 900));
    final tile = find.byType(PosterTile).first;
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    final start = tester.getRect(tile).left;
    await tester.tap(tile);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    // У польоті постер намальовано поверх обох сторінок.
    expect(find.byType(FittedBox), findsOne);
    final left = tester.getRect(find.byType(FittedBox)).left;
    await tester.pumpAndSettle();
    expect(find.byType(FittedBox), findsNothing);
    final end = tester.getRect(poster()).left;
    expect(left, allOf(greaterThan(start), lessThan(end)));
  });

  testWidgets('без анімацій у системі все з’являється одразу', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await pumpApp(tester, size: const Size(400, 900));
    final tile = find.byType(PosterTile).first;
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pump();
    await tester.pump();
    expect(find.byType(FittedBox), findsNothing);
    final page = find.byType(TitlePage);
    expect(page, findsOne);
    final fades = tester.widgetList<FadeTransition>(
      find.ancestor(of: page, matching: find.byType(FadeTransition)),
    );
    expect(fades.map((f) => f.opacity.value), everyElement(1));
  });

  testWidgets('плитки випливають каскадом, а додані згодом видно одразу', (
    tester,
  ) async {
    var count = 2;
    late StateSetter update;
    Widget app({required bool still}) => MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: StatefulBuilder(
          builder: (_, setState) {
            update = setState;
            return Cascade(
              builder: (_, item) => Column(
                children: [for (var i = 0; i < count; i++) item(i, Text('$i'))],
              ),
            );
          },
        ),
      ),
    );
    double opacity(String text) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;

    await tester.pumpWidget(app(still: false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity('0'), greaterThan(opacity('1')));
    await tester.pumpAndSettle();
    update(() => count = 3);
    await tester.pump();
    expect(opacity('2'), 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(still: true));
    expect(opacity('0'), 1);
  });
}
