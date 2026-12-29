import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/request_queue.dart';
import 'package:toloka_client/sources/site_gate.dart';

void main() {
  test('запити стартують із паузою, а потрібні людині — першими', () async {
    final gate = SiteGate(gap: const Duration(milliseconds: 40));
    final order = <String>[];
    final starts = <int>[];
    final watch = Stopwatch()..start();
    Future<void> go(String name, CancelSignal cancel) async {
      await gate.enter(cancel);
      order.add(name);
      starts.add(watch.elapsedMilliseconds);
    }

    final cancel = CancelSignal();
    final background = cancel.inBackground();
    await Future.wait([
      go('перший', background),
      go('плитка 1', background),
      go('плитка 2', background),
      go('пошук', cancel),
    ]);
    expect(order, ['перший', 'пошук', 'плитка 1', 'плитка 2']);
    for (var i = 1; i < starts.length; i++) {
      expect(starts[i] - starts[i - 1], greaterThanOrEqualTo(35));
    }
  });

  test('скасований запит не займає черги', () async {
    final gate = SiteGate(gap: const Duration(milliseconds: 20));
    final cancel = CancelSignal();
    await gate.enter(CancelSignal());
    final waiting = gate.enter(cancel.inBackground());
    cancel.cancel();
    await expectLater(waiting, throwsA(isA<SourceException>()));
  });

  test('після відмови стоять лише фонові запити, щоразу довше', () async {
    var now = DateTime(2026);
    final gate = SiteGate(gap: Duration.zero, now: () => now);
    final cancel = CancelSignal();
    final background = cancel.inBackground();
    final paused = throwsA(isA<SitePausedException>());

    gate.refused();
    // Відповідь на запит, надісланий ще до паузи.
    gate.refused();
    await gate.enter(cancel);
    await expectLater(gate.enter(background), paused);
    now = now.add(const Duration(minutes: 1));
    await gate.enter(background);

    gate.refused();
    now = now.add(const Duration(minutes: 1));
    await expectLater(gate.enter(background), paused);
    now = now.add(const Duration(minutes: 1));
    await gate.enter(background);

    gate.refused();
    gate.succeeded();
    await gate.enter(background);
  });

  test('спільна пауза не подовжує власної паузи черги', () async {
    var paused = true;
    final queue = RequestQueue<String>((id, cancel) async {
      expect(cancel.background, id != 'людина');
      if (paused) throw const SitePausedException();
      return id;
    }, gap: Duration.zero);
    final cancel = CancelSignal();
    await expectLater(
      queue.get('плитка', cancel),
      throwsA(isA<SitePausedException>()),
    );
    paused = false;
    expect(await queue.get('плитка', cancel), 'плитка');
    expect(await queue.get('людина', cancel, urgent: true), 'людина');
  });

  test('без входу черга не чекає: сайту нічого не надіслано', () async {
    final queue = RequestQueue<String>(
      (id, cancel) async => throw const SignedOutException(),
      gap: const Duration(minutes: 1),
    );
    await Future.wait([
      for (final id in ['1', '2', '3'])
        expectLater(
          queue.get(id, CancelSignal()),
          throwsA(isA<SignedOutException>()),
        ),
    ]).timeout(const Duration(seconds: 5));
  });
}
