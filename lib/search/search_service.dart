import 'dart:async';

import '../log.dart';
import '../sources/release_source.dart';
import 'matching.dart';
import 'models.dart';
import 'ranking.dart';

/// Усе, що джерело враховує у запиті. Решта фільтрів діє вже на пристрої.
typedef _PageKey = (
  String source,
  String title,
  DateTime? addedFrom,
  String? cursor,
);

class SearchService {
  SearchService(
    this.sources, {
    this.maxPages = 20,
    this.pageGap = const Duration(milliseconds: 500),
  });

  static const _cacheAge = Duration(minutes: 5);

  final List<ReleaseSource> sources;

  /// Найбільше сторінок з одного джерела за пошук.
  final int maxPages;

  /// Пауза між сторінками, щоб не навантажувати сайт.
  final Duration pageGap;

  /// Завдяки збереженим сторінкам зміна фільтра не повторює запитів.
  final _pages = <_PageKey, ({DateTime loadedAt, SourcePage page})>{};

  /// Одразу видає стан очікування, далі — оновлення після кожної сторінки.
  /// Скасування підписки скасовує незавершені запити.
  /// [fresh] — не брати сторінок, збережених попереднім пошуком.
  Stream<SearchResult> search(SearchQuery query, {bool fresh = false}) {
    _pages.removeWhere(
      (key, saved) =>
          (fresh && key.$2 == query.title) ||
          DateTime.now().difference(saved.loadedAt) > _cacheAge,
    );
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
      var matched = false;
      String? cursor;
      SourceStatus? failure;
      try {
        for (var count = 1; ; count++) {
          final page = await _page(source, query, cursor, cancel);
          if (cancel.isCancelled) return;
          final before = seen.length;
          for (final release in page.releases) {
            seen.add(release.id);
            if (!passesFilters(release, query)) continue;
            matched = true;
            found.putIfAbsent((release.source, release.id), () => release);
          }
          cursor = page.nextCursor;
          // Сторінка без нових роздач означає, що сайт не зважає на номер.
          if (cursor == null || count >= maxPages || seen.length == before) {
            break;
          }
          emit();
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

  Future<SourcePage> _page(
    ReleaseSource source,
    SearchQuery query,
    String? cursor,
    CancelSignal cancel,
  ) async {
    final key = (source.id, query.title, query.addedFrom, cursor);
    if (_pages[key] case final saved?) return saved.page;
    if (cursor != null) {
      await Future.any([Future<void>.delayed(pageGap), cancel.whenCancelled]);
      if (cancel.isCancelled) return const SourcePage([]);
    }
    final page = await source
        .search(query, cursor: cursor, cancel: cancel)
        .timeout(source.timeout);
    _pages[key] = (loadedAt: DateTime.now(), page: page);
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
