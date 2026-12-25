import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/title_group.dart';
import '../sources/tmdb.dart';
import 'catalog_page.dart';
import 'catalog_tile.dart';
import 'device.dart';
import 'providers.dart';
import 'theme.dart';
import 'tiles.dart';

/// Схожі фільми за порадою TMDB. Якщо їх немає, блок не займає місця.
class RecommendationsBlock extends ConsumerStatefulWidget {
  const RecommendationsBlock({super.key, required this.group});

  final TitleGroup group;

  @override
  ConsumerState<RecommendationsBlock> createState() =>
      _RecommendationsBlockState();
}

class _RecommendationsBlockState extends ConsumerState<RecommendationsBlock> {
  ScrollPosition? _scroll;

  /// Список готує блоки ще до того, як вони з'являться. Поки цей не видно,
  /// замість плиток порожнє місце, щоб не питати трекери завчасно.
  bool _seen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.of(context).position;
    if (scroll == _scroll) return;
    _scroll?.removeListener(_check);
    _scroll = scroll;
    if (!_seen) scroll.addListener(_check);
  }

  @override
  void dispose() {
    _scroll?.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final box = context.findRenderObject();
    final scroll = _scroll;
    if (_seen || scroll == null || box is! RenderBox || !box.hasSize) return;
    if (box.size.isEmpty) return;
    final top = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
    if (top >= scroll.pixels + scroll.viewportDimension) return;
    scroll.removeListener(_check);
    setState(() => _seen = true);
  }

  @override
  Widget build(BuildContext context) {
    final titles =
        ref.watch(recommendationsProvider(widget.group)).value ??
        const <TmdbTitle>[];
    if (titles.isEmpty) return const SizedBox.shrink();
    final tv = ref.watch(isTvProvider);
    final width = TileMetrics.of(context, tv: tv).poster;
    if (!_seen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _check();
      });
    }
    return TileRail(
      title: 'Рекомендації',
      itemCount: titles.length,
      itemWidth: width,
      itemHeight: PosterTile.height(context, width, tv: tv),
      cacheExtent: CatalogGrid.cacheExtent(tv: tv),
      itemBuilder: (_, index) => _seen
          ? CatalogTile(
              key: ValueKey((titles[index].kind, titles[index].id)),
              title: titles[index],
              heroPrefix: 'recommended',
            )
          : const SizedBox.shrink(),
    );
  }
}
