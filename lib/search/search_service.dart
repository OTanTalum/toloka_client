import 'dart:async';
import 'dart:math';

import '../log.dart';
import '../sources/release_source.dart';
import '../sources/video_index_source.dart';
import '../sources/jackett_source.dart';
import 'known_searches.dart';
import 'matching.dart';
import 'models.dart';
import 'page_cache.dart';
import 'ranking.dart';

class SearchService {
  SearchService(
    this.sources, {
    this.maxPages = 20,
    this.pageGap = const Duration(milliseconds: 500),
    PageCache? pages,
    KnownSearches? known,
    this._now = DateTime.now,
  }) : _pages = pages ?? MemoryPageCache(),
       _known = known ?? KnownSearches();

  /// Стільки сторінок із джерела бере пошук, доки людина не попросить ще.
  static const pageStep = 3;

  static const cacheAge = Duration(hours: 1);

  /// Мазепа нумерує сторінки в межах одного пошуку й за якийсь час його забуває.
  static const _cursorAge = Duration(minutes: 5);

  final List<ReleaseSource> sources;

  /// Найбільше сторінок з одного джерела за пошук.
  final int maxPages;

  /// Пауза між сторінками, щоб не навантажувати сайт.
  final Duration pageGap;

  /// Завдяки збереженим сторінкам зміна фільтра не повторює запитів.
  final PageCache _pages;
  final KnownSearches _known;
  final DateTime Function() _now;

  /// Одразу видає стан очікування, далі — оновлення після кожної сторінки.
  /// Скасування підписки скасовує незавершені запити.
  /// [fresh] — не брати сторінок, збережених попереднім пошуком.
  /// [pages] — скільки сторінок брати з джерела, типово [maxPages].
  /// [reuse] — досить і ширшого пошуку, який уже все показав: тоді у відповіді
  /// можуть бути й роздачі інших фільмів.
  Stream<SearchResult> search(
    SearchQuery query, {
    bool fresh = false,
    int? pages,
    bool reuse = false,
  }) {
    final limit = min(pages ?? maxPages, maxPages);
    final selected = [
      for (final s in sources)
        if (query.sources?.contains(s.id) ?? true) s,
    ];
    final signals = {for (final s in selected) s.id: CancelSignal()};
    final reports = {
      for (final s in selected) s.id: _report(s, SourceStatus.pending),
    };
    final found = <(String, String), Release>{};
    late final StreamController<SearchResult> controller;

    void emit() {
      final releases = found.values.toList()..sort(compareReleases);
      controller.add(
        SearchResult(
          releases: List.unmodifiable(releases.take(query.limit)),
          sources: List.unmodifiable(reports.values),
          truncated: releases.length > query.limit,
        ),
      );
    }

    Future<void> run(ReleaseSource source) async {
      final cancel = signals[source.id]!;
      final seen = <String>{};
      final all = <Release>[];
      var matched = false;
      String? cursor;
      SourceStatus? failure;
      try {
        final known = reuse ? _known.find(source.id, query.title) : null;
        final saved = known != null
            ? [SourcePage(known)]
            : fresh
            ? const <SourcePage>[]
            : await _saved(source, query, limit);
        for (var count = 1; ; count++) {
          if (cancel.isCancelled) return;
          final page = count <= saved.length
              ? saved[count - 1]
              : await _load(source, query, cursor, cancel);
          if (cancel.isCancelled) return;
          final before = seen.length;
          for (final release in page.releases) {
            if (seen.add(release.id)) all.add(release);
            if (!passesFilters(release, query)) continue;
            matched = true;
            found.putIfAbsent((release.source, release.id), () => release);
          }
          cursor = page.nextCursor;
          // Сторінка без нових роздач означає, що сайт не зважає на номер.
          if (cursor == null || count >= limit ||
              (seen.length == before && page.releases.isNotEmpty)) {
            break;
          }
          emit();
        }
        if (cursor == null && known == null) {
          _known.add(source.id, query.title, all);
        }
      } on TimeoutException {
        cancel.cancel();
        failure = SourceStatus.timeout;
      } on SourceException catch (e) {
        failure = e.status;
        // Найчастіше це означає, що сайт змінив сторінку. Скасований запит
        // теж завершується збоєм, але це не помилка.
        if (!cancel.isCancelled &&
            const {
              SourceStatus.parseError,
              SourceStatus.failed,
            }.contains(e.status)) {
          appLog.add(source.displayName, e);
        }
      } catch (e, stack) {
        // Збій одного адаптера не має ховати результати інших.
        failure = SourceStatus.failed;
        appLog.add(source.displayName, e, stack);
      }
      if (controller.isClosed || !controller.hasListener) return;
      reports[source.id] = _report(
        source,
        failure ?? (matched ? SourceStatus.ok : SourceStatus.empty),
        hasMore: cursor != null,
      );
      emit();
    }

    controller = StreamController(
      onListen: () async {
        emit();
        if (fresh) {
          _known.forget(query.title);
          await _pages.forget(_title(query));
        }
        await Future.wait(selected.map(run));
        await controller.close();
      },
      onCancel: () {
        for (final signal in signals.values) {
          signal.cancel();
        }
      },
    );
    return controller.stream;
  }

  static String _title(SearchQuery query) => query.title.trim().toLowerCase();

  static PageKey _key(
    ReleaseSource source,
    SearchQuery query,
    String? cursor,
  ) => (
    source: switch (source) {
      VideoIndexSource() => source.cacheKey,
      JackettSource(displayName: 'The Pirate Bay') => '${source.id}:video:${source.adultVideo}',
      _ => source.id,
    },
    title: _title(query),
    addedFrom: query.addedFrom,
    cursor: cursor,
  );

  /// Збережені сторінки від першої, не більше за [limit].
  Future<List<SourcePage>> _saved(
    ReleaseSource source,
    SearchQuery query,
    int limit,
  ) async {
    final pages = <SourcePage>[];
    String? cursor;
    while (pages.length < limit) {
      final saved = await _pages.load(_key(source, query, cursor));
      if (saved == null) break;
      final age = _now().difference(saved.loadedAt);
      if (age > cacheAge) break;
      pages.add(saved.page);
      cursor = saved.page.nextCursor;
      if (cursor == null) break;
      // Далі доведеться питати сайт, а він міг уже забути цей пошук.
      if (pages.length < limit &&
          age > _cursorAge &&
          await _pages.load(_key(source, query, cursor)) == null) {
        return const [];
      }
    }
    return pages;
  }

  Future<SourcePage> _load(
    ReleaseSource source,
    SearchQuery query,
    String? cursor,
    CancelSignal cancel,
  ) async {
    if (cursor != null) {
      await Future.any([Future<void>.delayed(pageGap), cancel.whenCancelled]);
      if (cancel.isCancelled) return const SourcePage([]);
    }
    final page = await source
        .search(query, cursor: cursor, cancel: cancel)
        .timeout(source.timeout);
    await _pages.save(_key(source, query, cursor), page);
    return page;
  }

  SourceReport _report(
    ReleaseSource source,
    SourceStatus status, {
    bool hasMore = false,
  }) => SourceReport(
    sourceId: source.id,
    sourceName: source.displayName,
    status: status,
    hasMore: hasMore,
  );
}
