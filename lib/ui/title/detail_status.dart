import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../sources/title_metadata.dart';
import '../common/formatting.dart';
import '../providers.dart';

class RatingLine extends ConsumerWidget {
  const RatingLine({super.key, required this.lookup, required this.series});
  final DetailKey lookup;
  final bool series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(titleMetadataProvider(lookup)).value;
    final id = info?.imdb;
    final imdb = id == null ? null : ref.watch(imdbScoreProvider((id, series)));
    if (id == null && info?.tmdb == null) return const SizedBox.shrink();
    Widget score(String name, Score? score, Color color, {bool loading = false}) {
      final value = score == null ? (loading ? '…' : '—') : '${score.value.toStringAsFixed(1)}/10';
      return DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text('$name  $value', style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.zero,
      child: Wrap(spacing: 8, runSpacing: 6, children: [
        score('IMDb', imdb?.value, const Color(0xffffd54f), loading: imdb?.isLoading ?? false),
        score('TMDB', info?.tmdb, const Color(0xff58dfcb)),
      ]),
    );
  }
}

class SourceProgress extends ConsumerWidget {
  const SourceProgress({super.key, required this.lookup});
  final DetailKey lookup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(detailScanProvider(lookup)).value;
    if (result == null || result.reports.isEmpty) return const SizedBox.shrink();
    final rows = result.reports;
    final done = rows.where((s) => s.status != SourceStatus.pending).length;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('Перевірено джерел  $done/${rows.length}'),
      children: [
        for (final row in rows)
          Builder(builder: (context) {
            final count = result.group?.releases.where((r) => r.source == row.sourceId).length ?? 0;
            final label = [
              if (count != 0) 'знайдено $count',
              if (row.status == SourceStatus.blocked) 'доступ обмежено (403)'
              else if (row.status != SourceStatus.ok && !(count > 0 && row.status == SourceStatus.empty))
                statusText(row.status),
              if (row.hasMore) 'перевірено частково',
            ].join(' · ');
            return ListTile(
              dense: true,
              title: Text(row.sourceName),
              subtitle: Text(label),
              leading: Icon(row.status.isError ? Icons.info_outline :
                  count > 0 ? Icons.check_circle_outline :
                  row.status == SourceStatus.pending ? Icons.schedule : Icons.remove),
            );
          }),
        TextButton.icon(
          onPressed: () {
            if (lookup.seed case final seed?) {
              ref.read(knownSearchesProvider).forget(seed.name);
            }
            ref.invalidate(detailScanProvider(lookup));
          },
          icon: const Icon(Icons.refresh),
          label: const Text('Оновити джерела'),
        ),
      ],
    );
  }
}
