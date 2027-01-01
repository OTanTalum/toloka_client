import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/awards.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../providers.dart';
import '../search/catalog_page.dart';

/// Учасники конкурсу однієї премії чи фестивалю за вибраний рік.
class AwardsPage extends ConsumerStatefulWidget {
  const AwardsPage({super.key, required this.event});

  final AwardEvent event;

  @override
  ConsumerState<AwardsPage> createState() => _AwardsPageState();
}

class _AwardsPageState extends ConsumerState<AwardsPage> {
  /// null — найновіший.
  int? _year;

  @override
  Widget build(BuildContext context) {
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    final event = widget.event;
    final table = ref.watch(awardsProvider);
    final all = table.value?.years(event) ?? const <int>[];
    final year = _year ?? all.firstOrNull;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(),
      body: CustomScrollView(
        key: ValueKey(year),
        scrollCacheExtent: CatalogGrid.cacheExtent(tv: tv),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: metrics.edge),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Semantics(
                    header: true,
                    child: Text(event.label, style: text.headlineMedium),
                  ),
                  Text(
                    event.description,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          if (all.isNotEmpty)
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                // Вибраний рік лишається на місці після зміни списку.
                key: const PageStorageKey('award years'),
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.edge,
                  vertical: 12,
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    for (final y in all)
                      ChoiceChip(
                        label: Text('$y'),
                        selected: y == year,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _year = y),
                      ),
                  ],
                ),
              ),
            ),
          if (year != null)
            _Entries(edition: (event: event, year: year))
          else
            _Status(
              loading: table.isLoading,
              failed: table.hasError,
              onRetry: () => ref.invalidate(awardsProvider),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}

class _Entries extends ConsumerWidget {
  const _Entries({required this.edition});

  final AwardEdition edition;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final provider = awardTitlesProvider(edition);
    final found = ref.watch(provider);
    final titles = found.value ?? const <AwardTitle>[];
    if (titles.isEmpty) {
      return _Status(
        loading: found.isLoading,
        failed: found.hasError,
        onRetry: () => ref.invalidate(provider),
      );
    }
    return PosterGrid(
      itemCount: titles.length,
      itemBuilder: (_, index) {
        final (:title, :entry) = titles[index];
        return CatalogTile(
          key: ValueKey((title.kind, title.id)),
          title: title,
          note: awardNote(edition.event, entry),
          heroPrefix: 'award',
          autofocus: tv && index == 0,
        );
      },
    );
  }
}

/// «Нагород: 4» чи «Номінацій: 2», а на фестивалі — переможець чи приз.
String? awardNote(AwardEvent event, AwardEntry entry) => event.festival
    ? (entry.wins > 0
          ? 'переможець'
          : entry.nominations > 1
          ? 'має приз'
          : null)
    : entry.wins > 0
    ? 'нагород: ${entry.wins}'
    : 'номінацій: ${entry.nominations}';

class _Status extends ConsumerWidget {
  const _Status({
    required this.loading,
    required this.failed,
    required this.onRetry,
  });

  final bool loading;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SliverFillRemaining(
    hasScrollBody: false,
    child: Center(
      child: loading
          ? const CircularProgressIndicator()
          : Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                Text(
                  failed
                      ? 'Не вдалося завантажити учасників'
                      : 'Учасників не знайдено',
                ),
                if (failed)
                  FilledButton(
                    autofocus: ref.watch(isTvProvider),
                    onPressed: onRetry,
                    child: const Text('Спробувати ще'),
                  ),
              ],
            ),
    ),
  );
}
