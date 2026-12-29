import 'package:flutter_test/flutter_test.dart';

import 'fake_tmdb.dart';
import 'pump_app.dart';

void main() {
  Future<void> openDune(WidgetTester tester, List<Uri> opened) async {
    await pumpApp(
      tester,
      tmdb: fakeTmdb(),
      opener: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    await search(tester, 'дюна');
    await tester.tap(find.text('Дюна').first);
    await tester.pumpAndSettle();
  }

  testWidgets('показує сервіси України й відкриває сторінку TMDB', (
    tester,
  ) async {
    final opened = <Uri>[];
    await openDune(tester, opened);
    expect(find.text('Де дивитися легально'), findsOneWidget);
    // Сервіс, який і продає, і показує за підпискою, стоїть один раз.
    expect(find.textContaining('HBO Max'), findsOneWidget);
    expect(find.text('Apple TV Store · Купівля'), findsOneWidget);
    expect(find.textContaining('Tubi'), findsNothing);
    expect(find.textContaining('JustWatch'), findsOneWidget);

    await tester.tap(find.text('HBO Max · За підпискою'));
    await tester.tap(find.text('Takflix'));
    await tester.pumpAndSettle();
    expect(opened.first.host, 'www.themoviedb.org');
    expect(opened.last.queryParameters['q'], 'Дюна');
    // Черга запитів робить паузу перед наступним.
    await tester.pump(const Duration(seconds: 5));
  });
}
