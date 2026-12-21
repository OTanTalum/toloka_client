import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/search_service.dart';
import 'package:toloka_client/sources/release_source.dart';

class FakeSource implements ReleaseSource {
  FakeSource(
    this.id,
    this.respond, {
    this.timeout = const Duration(seconds: 5),
  });

  @override
  final String id;
  @override
  final Duration timeout;
  final Future<SourcePage> Function() respond;
  CancelSignal? cancel;

  @override
  String get displayName => id;

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) {
    this.cancel = cancel;
    return respond();
  }
}

Release dune(String source, String id) => Release(
  id: id,
  source: source,
  title: 'Дюна',
  sourceUrl: Uri.parse('https://example.com'),
);

final query = SearchQuery(title: 'дюна');

void main() {
  test('показує швидке джерело, не чекаючи повільного', () async {
    final slow = Completer<SourcePage>();
    final service = SearchService([
      FakeSource('fast', () async => SourcePage([dune('fast', '1')])),
      FakeSource('slow', () => slow.future),
    ]);
    final results = StreamIterator(service.search(query));

    await results.moveNext();
    expect(results.current.releases, isEmpty);
    expect(results.current.isComplete, isFalse);

    await results.moveNext();
    expect(results.current.releases, hasLength(1));
    expect(results.current.isComplete, isFalse);

    slow.complete(SourcePage([dune('slow', '1')]));
    await results.moveNext();
    // Однаковий id у різних джерел — це різні релізи.
    expect(results.current.releases, hasLength(2));
    expect(results.current.isComplete, isTrue);
    expect(results.current.isPartial, isFalse);
    expect(await results.moveNext(), isFalse);
  });

  test('збої джерел мають власні статуси й не ховають результати', () async {
    final hanging = FakeSource(
      'hanging',
      () => Completer<SourcePage>().future,
      timeout: const Duration(milliseconds: 10),
    );
    final result = await SearchService([
      FakeSource('ok', () async => SourcePage([dune('ok', '1')])),
      FakeSource('empty', () async => const SourcePage([])),
      FakeSource(
        'auth',
        () async => throw const SourceException(SourceStatus.authRequired),
      ),
      FakeSource('bug', () => throw StateError('bug')),
      hanging,
    ]).search(query).last;

    expect(
      {for (final s in result.sources) s.sourceId: s.status},
      {
        'ok': SourceStatus.ok,
        'empty': SourceStatus.empty,
        'auth': SourceStatus.authRequired,
        'bug': SourceStatus.failed,
        'hanging': SourceStatus.timeout,
      },
    );
    expect(result.releases, hasLength(1));
    expect(result.isPartial, isTrue);
    expect(hanging.cancel!.isCancelled, isTrue);
  });

  test('прибирає повтор source + id, позначає ліміт і сторінки', () async {
    final service = SearchService([
      FakeSource(
        's',
        () async => SourcePage([
          dune('s', '1'),
          dune('s', '1'),
          dune('s', '2'),
        ], nextCursor: 'page-2'),
      ),
    ]);
    final full = await service.search(query).last;
    expect(full.releases, hasLength(2));
    expect(full.truncated, isFalse);
    expect(full.isPartial, isTrue);

    final limited = await service
        .search(SearchQuery(title: 'дюна', limit: 1))
        .last;
    expect(limited.releases, hasLength(1));
    expect(limited.truncated, isTrue);
  });

  test('опитує лише вибрані джерела', () async {
    final skipped = FakeSource('b', () async => const SourcePage([]));
    final result = await SearchService([
      FakeSource('a', () async => const SourcePage([])),
      skipped,
    ]).search(SearchQuery(title: 'дюна', sources: {'a'})).last;
    expect(result.sources.single.sourceId, 'a');
    expect(skipped.cancel, isNull);
  });

  test('скасування підписки скасовує запит', () async {
    final pending = Completer<SourcePage>();
    final source = FakeSource('s', () => pending.future);
    final subscription = SearchService([source]).search(query).listen((_) {});
    await pumpEventQueue();
    await subscription.cancel();
    expect(source.cancel!.isCancelled, isTrue);
    pending.complete(SourcePage([dune('s', '1')]));
    await pumpEventQueue();
  });
}
