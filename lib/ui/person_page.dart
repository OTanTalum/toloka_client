import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sources/tmdb.dart';
import 'cast_block.dart';
import 'catalog_tile.dart';
import 'device.dart';
import 'motion.dart';
import 'providers.dart';
import 'theme.dart';
import 'tiles.dart';

/// Сторінка актора: усі його фільми й серіали. Кольорові є на трекерах.
class PersonPage extends ConsumerWidget {
  const PersonPage({super.key, required this.actor, required this.heroTag});

  final TmdbActor actor;
  final Object heroTag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    final found = ref.watch(filmographyProvider(actor.id));
    final roles = found.value ?? const <TmdbRole>[];
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(),
      body: CustomScrollView(
        // Кожна плитка поза екраном — зайвий запит до трекера.
        // Пульту потрібен один ряд наперед.
        scrollCacheExtent: ScrollCacheExtent.pixels(tv ? 200 : 0),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: metrics.edge),
            sliver: SliverToBoxAdapter(
              child: Row(
                spacing: 20,
                children: [
                  SizedBox(
                    width: 112,
                    child: AspectRatio(
                      aspectRatio: 2 / 3,
                      child: ImageHero(
                        tag: heroTag,
                        child: ClipRRect(
                          borderRadius: tileRadius,
                          child: PersonPhoto(url: actor.photo),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(actor.name, style: text.headlineMedium),
                        const Text(
                          'Фільмів із замком немає на трекерах.',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (roles.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: found.isLoading
                    ? const CircularProgressIndicator()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 12,
                        children: [
                          Text(
                            found.hasError
                                ? 'Не вдалося завантажити фільми'
                                : 'Фільмів не знайдено',
                          ),
                          if (found.hasError)
                            FilledButton(
                              autofocus: tv,
                              onPressed: () =>
                                  ref.invalidate(filmographyProvider(actor.id)),
                              child: const Text('Спробувати ще'),
                            ),
                        ],
                      ),
              ),
            )
          else
            PosterGrid(
              itemCount: roles.length,
              itemBuilder: (_, index) {
                final (:title, :character) = roles[index];
                return CatalogTile(
                  key: ValueKey((title.kind, title.id)),
                  title: title,
                  note: character,
                  heroPrefix: 'person',
                  autofocus: tv && index == 0,
                );
              },
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}
