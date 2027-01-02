import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/kind_chips.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../search/catalog_page.dart';
import 'history_picks.dart';

/// Усе схоже на переглянуте. Довантажується, коли догорнули до кінця.
class HistoryPicksPage extends ConsumerStatefulWidget {
  const HistoryPicksPage({super.key, required this.kind});

  static const title = 'Схоже на переглянуте';

  /// Тип, показаний спершу. null — і фільми, і серіали.
  final TitleKind? kind;

  @override
  ConsumerState<HistoryPicksPage> createState() => _HistoryPicksPageState();
}

class _HistoryPicksPageState extends ConsumerState<HistoryPicksPage> {
  late TitleKind? _kind = widget.kind;

  @override
  Widget build(BuildContext context) {
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    final text = Theme.of(context).textTheme;
    final found = ref.watch(historyPicksProvider);
    final picks = found.value;
    final watched = picks?.watched ?? const [];
    final titles = [
      for (final title in picks?.titles ?? const [])
        if (_kind == null || title.kind == _kind) title,
    ];
    return Scaffold(
      appBar: AppBar(),
      body: CustomScrollView(
        key: ValueKey(_kind),
        scrollCacheExtent: CatalogGrid.cacheExtent(tv: tv),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: metrics.edge),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      HistoryPicksPage.title,
                      style: text.headlineMedium,
                    ),
                  ),
                  if (watched.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Бо ви дивилися: '
                        '${watched.map((t) => t.title).join(', ')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  // TMDB радить до фільму фільми, а до серіалу серіали.
                  if ({for (final t in watched) t.kind}.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: KindChips(
                        selected: _kind,
                        onSelected: (kind) => setState(() => _kind = kind),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (titles.isNotEmpty)
            PosterGrid(
              itemCount: titles.length,
              itemBuilder: (_, index) => CatalogTile(
                key: ValueKey((titles[index].kind, titles[index].id)),
                title: titles[index],
                heroPrefix: 'picks',
                autofocus: tv && index == 0,
              ),
            ),
          if (picks != null && picks.hasMore)
            LoadMoreRow(
              page: picks.titles.length,
              failed: picks.failed,
              onLoad: ref.read(historyPicksProvider.notifier).loadMore,
            )
          else if (titles.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: found.isLoading
                    ? const CircularProgressIndicator()
                    : const Text('Нічого не знайдено'),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}
