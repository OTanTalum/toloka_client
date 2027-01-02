import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../common/device.dart';
import '../common/kind_chips.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../providers.dart';
import '../search/catalog_page.dart';
import '../title/release_actions.dart';
import 'latest_state.dart';

/// Увесь ряд головної сіткою. Старіші роздачі довантажуються сторінками.
class LatestPage extends ConsumerStatefulWidget {
  const LatestPage({super.key, required this.section, required this.kind});

  final LatestSection section;

  /// Тип, показаний спершу. null — і фільми, і серіали.
  final TitleKind? kind;

  @override
  ConsumerState<LatestPage> createState() => _LatestPageState();
}

class _LatestPageState extends ConsumerState<LatestPage> {
  /// Скільки сторінок поспіль вантажити, якщо в них немає нічого для розділу.
  static const _emptyPages = 3;

  late TitleKind? _kind = widget.kind;

  /// Скільки плиток було й після якої сторінки їх востаннє побільшало.
  int _shown = 0;
  int _grewAt = 0;

  @override
  Widget build(BuildContext context) {
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    final sources = ref.watch(sourcesProvider);
    final older = ref.watch(olderReleasesProvider);
    final groups = [
      for (final g in ref.watch(allLatestProvider))
        if (widget.section.has(g) && (_kind == null || g.kind == _kind)) g,
    ];
    if (groups.length != _shown) {
      _shown = groups.length;
      _grewAt = older.pages;
    }
    final load = ref.read(olderReleasesProvider.notifier).loadMore;

    return Scaffold(
      appBar: AppBar(),
      body: CustomScrollView(
        key: ValueKey(_kind),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: metrics.edge),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      widget.section.title,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  KindChips(
                    selected: _kind,
                    onSelected: (kind) => setState(() {
                      _kind = kind;
                      _grewAt = older.pages;
                    }),
                  ),
                ],
              ),
            ),
          ),
          PosterGrid(
            itemCount: groups.length,
            itemBuilder: (_, index) {
              final group = groups[index];
              final tag = 'section/${group.key}';
              return PosterTile(
                key: ValueKey(group.key),
                group: group,
                heroTag: tag,
                autofocus: tv && index == 0,
                note: widget.section.showSource
                    ? sourceNames(sources, group)
                    : null,
                onTap: () => ref.openTitle(group, heroTag: tag),
              );
            },
          ),
          if (older.hasMore && older.pages - _grewAt >= _emptyPages)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: FilledButton(
                    onPressed: () => setState(() => _grewAt = older.pages),
                    child: const Text('Шукати далі'),
                  ),
                ),
              ),
            )
          else if (older.hasMore)
            LoadMoreRow(page: older.pages, failed: older.failed, onLoad: load)
          else if (groups.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(48),
                child: Text(
                  'Серед новинок такого зараз немає',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}
