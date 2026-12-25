import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/licenses.dart';

import 'pump_app.dart';

void main() {
  testWidgets('тексти ліцензій є у збірці', (tester) async {
    final entries = await tester.runAsync(() => bundledLicenses().toList());
    String text(String name) => entries!
        .singleWhere((e) => e.packages.contains(name))
        .paragraphs
        .map((p) => p.text)
        .join('\n');
    expect(text('Кінотолока'), contains('GNU GENERAL PUBLIC LICENSE'));
    expect(text('mpv, FFmpeg'), contains('GNU LESSER GENERAL PUBLIC LICENSE'));
    expect(text('libtorrent'), contains('Arvid Norberg'));
  });

  testWidgets('ліцензії відкриваються з налаштувань', (tester) async {
    await pumpApp(tester, size: const Size(320, 568));
    await openTab(tester, 'Налаштування');
    await tester.scrollUntilVisible(
      find.text('Ліцензії'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ліцензії'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LicensePage), findsOneWidget);
  });
}
