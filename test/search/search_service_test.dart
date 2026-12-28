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

/// Сторінка номер N має адресу «N» і релізи з [pages].
class PagedSource implements ReleaseSource {
  PagedSource(this.pages, {this.failAt});

  final List<List<Release>> pages;
  int? failAt;
  final requested = <String?>[];

  @override
  String get id => 's';
  @override
  String get displayName => id;
  @override
  Duration get timeout => const Duration(seconds: 5);

  @override
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  }) async {
    requested.add(cursor);
    final index = int.parse(cursor ?? '0');
    if (index == failAt) throw const SourceException(SourceStatus.rateLimited);
    return SourcePage(
      pages[index],
      nextCursor: index + 1 < pages.length ? '${index + 1}' : null,
    );
  }
}

SearchService paged(ReleaseSource source, {int maxPages = 20}) =>
    SearchService([source], maxPages: maxPages, pageGap: Duration.zero);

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
    ], maxPages: 1);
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

  test('довантажує всі сторінки й показує їх поступово', () async {
    final source = PagedSource([
      for (var i = 0; i < 3; i++) [dune('s', '$i')],
    ]);
    final results = await paged(source).search(query).toList();
    expect(results.map((r) => r.releases.length), [0, 1, 2, 3]);
    expect(results.map((r) => r.isComplete), [false, false, false, true]);
    expect(results.last.isPartial, isFalse);
    expect(source.requested, [null, '1', '2']);
  });

  test('знаходить реліз на наступній сторінці за роком і сезоном', () async {
    final wanted = Release(
      id: 'x',
      source: 's',
      title: 'Дюна',
      year: 2024,
      seasons: (first: 1, last: 3),
      sourceUrl: Uri.parse('https://example.com'),
    );
    final result =
        await paged(
              PagedSource([
                [dune('s', '1')],
                [wanted],
              ]),
            )
            .search(
              SearchQuery(
                title: 'дюна',
                years: (from: 2024, to: 2024),
                season: 2,
              ),
            )
            .last;
    expect(result.releases.single.id, 'x');
    expect(result.sources.single.status, SourceStatus.ok);
  });

  test('зупиняється на межі сторінок і на повторі сторінки', () async {
    final many = PagedSource([
      for (var i = 0; i < 5; i++) [dune('s', '$i')],
    ]);
    final capped = await paged(many, maxPages: 2).search(query).last;
    expect(many.requested, hasLength(2));
    expect(capped.sources.single.hasMore, isTrue);

    final same = PagedSource([
      for (var i = 0; i < 5; i++) [dune('s', '1')],
    ]);
    final repeated = await paged(same).search(query).last;
    expect(same.requested, hasLength(2));
    expect(repeated.releases, hasLength(1));
    expect(repeated.isPartial, isTrue);
  });

  test('збій наступної сторінки не губить попередніх', () async {
    final source = PagedSource([
      [dune('s', '1')],
      [dune('s', '2')],
    ], failAt: 1);
    final service = paged(source);
    final failed = await service.search(query).last;
    expect(failed.releases, hasLength(1));
    expect(failed.sources.single.status, SourceStatus.rateLimited);
    expect(failed.isPartial, isTrue);

    // Повтор бере першу сторінку зі збережених і пробує лише другу.
    source.failAt = null;
    expect((await service.search(query).last).releases, hasLength(2));
    expect(source.requested, [null, '1', '1']);
  });

  test('зміна фільтра не повторює запитів, новий пошук повторює', () async {
    final source = PagedSource([
      [dune('s', '1')],
      [dune('s', '2')],
    ]);
    final service = paged(source);
    await service.search(query).last;
    await service
        .search(SearchQuery(title: 'дюна', years: (from: 2021, to: 2021)))
        .last;
    expect(source.requested, hasLength(2));
    await service.search(query, fresh: true).last;
    expect(source.requested, hasLength(4));
  });

  test('спершу кілька сторінок, решта продовжує з того ж місця', () async {
    final source = PagedSource([
      for (var i = 0; i < 5; i++) [dune('s', '$i')],
    ]);
    final service = paged(source);
    final first = await service.search(query, pages: 3).last;
    expect(first.releases, hasLength(3));
    expect(first.isExhaustive, isFalse);
    final rest = await service.search(query, pages: 6).last;
    expect(rest.releases, hasLength(5));
    expect(rest.isExhaustive, isTrue);
    expect(source.requested, [null, '1', '2', '3', '4']);
  });

  test('давню нумерацію сторінок не продовжує, повну видачу бере', () async {
    var now = DateTime.now();
    final source = PagedSource([
      for (var i = 0; i < 3; i++) [dune('s', '$i')],
    ]);
    final service = SearchService(
      [source],
      pageGap: Duration.zero,
      now: () => now,
    );
    await service.search(query, pages: 1).last;
    now = now.add(const Duration(minutes: 10));
    await service.search(query).last;
    expect(source.requested, [null, null, '1', '2']);
    await service.search(query).last;
    expect(source.requested, hasLength(4));
    now = now.add(const Duration(hours: 2));
    await service.search(query).last;
    expect(source.requested, hasLength(7));
  });

  test('вужчий пошук бере відповідь ширшого, лише коли дозволено', () async {
    final source = PagedSource([
      [dune('s', '1')],
    ]);
    final service = paged(source);
    await service.search(query).last;
    final narrow = SearchQuery(title: 'дюна друга');
    final reused = await service.search(narrow, reuse: true).last;
    expect(reused.releases, hasLength(1));
    expect(source.requested, hasLength(1));
    await service.search(narrow).last;
    expect(source.requested, hasLength(2));
  });

  test('непідключене джерело не робить видачу неповною', () async {
    Future<SearchResult> after(SourceStatus status) => SearchService([
      FakeSource('ok', () async => SourcePage([dune('ok', '1')])),
      FakeSource('b', () async => throw SourceException(status)),
    ]).search(query).last;
    expect((await after(SourceStatus.authRequired)).isExhaustive, isTrue);
    expect((await after(SourceStatus.timeout)).isExhaustive, isFalse);
  });

  test('скасування між сторінками зупиняє довантаження', () async {
    final source = PagedSource([
      [dune('s', '1')],
      [dune('s', '2')],
    ]);
    final service = SearchService([
      source,
    ], pageGap: const Duration(milliseconds: 20));
    await service.search(query).firstWhere((r) => r.releases.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(source.requested, hasLength(1));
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
