import 'dart:async';

import '../sources/release_source.dart';
import '../sources/demo_source.dart';
import 'known_searches.dart';
import '../sources/title_metadata.dart';
import '../sources/video_index_source.dart';
import '../sources/yts_source.dart';
import 'matching.dart';
import 'models.dart';
import 'title_group.dart';
import 'title_parser.dart';

typedef DetailResult = ({TitleGroup? group, List<SourceReport> reports});

/// Окрема черга на джерело. Скасування сторінки зупиняє всі черги.
Stream<DetailResult> detailSearch({
  required TitleGroup target,
  required List<ReleaseSource> sources,
  required TitleMetadata metadata,
  required CancelSignal cancel,
  KnownSearches? known,
  Duration gap = const Duration(milliseconds: 500),
}) {
  final names = <String, String>{};
  for (final name in [...metadata.names, ...target.names]) {
    if (normalName(name).isNotEmpty) names.putIfAbsent(normalName(name), name.trim);
  }
  final items = {
    for (final r in target.releases) (r.source, r.id): r,
  };
  final reports = <String, SourceReport>{};
  final out = StreamController<DetailResult>();
  void emit() {
    if (cancel.isCancelled || out.isClosed) return;
    out.add((
      group: items.isEmpty ? null : TitleGroup.details(target, items.values),
      reports: List.unmodifiable(reports.values),
    ));
  }

  bool matches(Release r) {
    if (!isVideo(r) || target.kind != r.kind) return false;
    if (!parseNames(r.title).map(normalName).any(names.containsKey)) return false;
    final expected = target.year;
    final year = r.year;
    if (expected == null || year == null) {
      return target.kind == TitleKind.series || target.isSameTitle(groupReleases([r]).single);
    }
    if (target.kind == TitleKind.series && r.seasons?.first != 1) return year >= expected - 1;
    return (year - expected).abs() <= 1;
  }

  Future<void> run(ReleaseSource source) async {
    final id = source.id;
    if (metadata.names.isEmpty && target.releases.any((r) => r.source == id) &&
        known?.find(id, target.name) != null) {
      reports[id] = SourceReport(sourceId: id, sourceName: source.displayName,
          status: SourceStatus.ok);
      emit();
      return;
    }
    final byId = source is YtsSource ||
        (source is VideoIndexSource && source.index == VideoIndex.eztv);
    final queries = <String>{
      if (byId && metadata.imdb != null) metadata.imdb!,
      ...names.values,
      for (final name in names.values)
        if (name.contains('-')) name.replaceAll('-', ' '),
    };
    var more = false;
    var any = false;
    var first = true;
    SourceStatus? error;
    try {
      for (final q in queries) {
        String? cursor;
        final cursors = <String?>{};
        do {
          if (cancel.isCancelled) return;
          if (!first && gap > Duration.zero && source is! DemoSource) {
            final wait = Completer<void>();
            final timer = Timer(gap, wait.complete);
            await Future.any([wait.future, cancel.whenCancelled]);
            timer.cancel();
          }
          if (cancel.isCancelled) return;
          first = false;
          cursors.add(cursor);
          final result = await source.search(SearchQuery(title: q),
              cursor: cursor, cancel: cancel).timeout(source.timeout);
          if (cancel.isCancelled) return;
          for (final r in result.releases) {
            // YTS і EZTV перевіряють ID кожного запису під час розбору.
            if (!(byId && q == metadata.imdb) && !matches(r)) continue;
            items[(id, r.id)] = r;
            any = true;
          }
          cursor = result.nextCursor;
          if (any) emit();
        } while (cursor != null && !cursors.contains(cursor) && cursors.length < 3);
        more |= cursor != null;
        if (any && byId && q == metadata.imdb) break;
      }
    } on SourceException catch (e) {
      error = e.status;
    } on TimeoutException {
      error = SourceStatus.timeout;
    } catch (_) {
      error = SourceStatus.failed;
    }
    reports[id] = SourceReport(
      sourceId: id, sourceName: source.displayName,
      status: error ?? (any ? SourceStatus.ok : SourceStatus.empty),
      hasMore: more,
    );
    emit();
  }

  out.onListen = () async {
    final eligible = sources.where((s) => s is! PartialSource ||
        s.mayHave(kind: target.kind, year: target.year ?? 0)).toList();
    for (final s in eligible) {
      reports[s.id] = SourceReport(
        sourceId: s.id, sourceName: s.displayName, status: SourceStatus.pending,
      );
    }
    emit();
    await Future.wait(eligible.map(run));
    await out.close();
  };
  out.onCancel = cancel.cancel;
  return out.stream;
}
