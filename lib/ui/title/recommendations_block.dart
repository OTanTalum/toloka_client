import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/title_group.dart';
import '../../sources/availability.dart';
import '../../sources/tmdb.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../providers.dart';
import '../search/catalog_page.dart';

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
    // Замість фільму, якого немає, радимо лише те, що можна дивитися.
    final instead = widget.group.releases.isEmpty;
    final checked = instead && _seen
        ? ref.watch(watchableProvider(widget.group)).value
        : null;
    final found = checked?.found ?? const <CatalogMatch>[];
    if (instead && (found.isNotEmpty || !(checked?.done ?? false))) {
      return TileRail(
        title: 'Схоже, що можна дивитися',
        // Доки нічого не знайдено, ряд лише тримає місце.
        itemCount: found.isEmpty ? 1 : found.length,
        itemWidth: width,
        itemHeight: PosterTile.height(context, width, tv: tv),
        itemBuilder: (_, index) {
          if (found.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          final (:title, :group) = found[index];
          return CatalogTile(
            key: ValueKey((title.kind, title.id)),
            title: title,
            heroPrefix: 'recommended',
            found: group,
          );
        },
      );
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
