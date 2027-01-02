import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/title_group.dart';
import '../../sources/availability.dart';
import '../../sources/tmdb.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/seen.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../providers.dart';
import '../search/catalog_page.dart';

/// Схожі фільми за порадою TMDB. Якщо їх немає, блок не займає місця.
class RecommendationsBlock extends ConsumerWidget {
  const RecommendationsBlock({
    super.key,
    required this.group,
    this.instead = false,
  });

  final TitleGroup group;

  /// Замість фільму, якого немає, радимо лише те, що можна дивитися.
  final bool instead;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final titles =
        ref.watch(recommendationsProvider(group)).value ?? const <TmdbTitle>[];
    if (titles.isEmpty) return const SizedBox.shrink();
    return SeenBuilder(
      builder: (context, ref, seen) => _rail(context, ref, titles, seen),
    );
  }

  Widget _rail(
    BuildContext context,
    WidgetRef ref,
    List<TmdbTitle> titles,
    bool seen,
  ) {
    final tv = ref.watch(isTvProvider);
    final width = TileMetrics.of(context, tv: tv).poster;
    final checked = instead && seen
        ? ref.watch(watchableProvider(group)).value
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
      itemBuilder: (_, index) => seen
          ? CatalogTile(
              key: ValueKey((titles[index].kind, titles[index].id)),
              title: titles[index],
              heroPrefix: 'recommended',
            )
          : const SizedBox.shrink(),
    );
  }
}
