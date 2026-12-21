import 'dart:async';

import '../sources/release_source.dart';
import 'matching.dart';
import 'models.dart';
import 'ranking.dart';

class SearchService {
  const SearchService(this.sources);

  final List<ReleaseSource> sources;

  /// Одразу видає стан очікування, далі — оновлення після кожного джерела.
  /// Скасування підписки скасовує незавершені запити.
  Stream<SearchResult> search(SearchQuery query) {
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
      SourceReport report;
      try {
        final page = await source
            .search(query, cancel: cancel)
            .timeout(source.timeout);
        final matching = page.releases.where((r) => passesFilters(r, query));
        for (final release in matching) {
          found.putIfAbsent((release.source, release.id), () => release);
        }
        report = _report(
          source,
          matching.isEmpty ? SourceStatus.empty : SourceStatus.ok,
          hasMore: page.nextCursor != null,
        );
      } on TimeoutException {
        cancel.cancel();
        report = _report(source, SourceStatus.timeout);
      } on SourceException catch (e) {
        report = _report(source, e.status);
      } catch (_) {
        // Збій одного адаптера не має ховати результати інших.
        report = _report(source, SourceStatus.failed);
      }
      if (controller.isClosed || !controller.hasListener) return;
      reports[source.id] = report;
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
