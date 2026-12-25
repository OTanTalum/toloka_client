import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/tmdb.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/motion.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../providers.dart';
import 'cast_block.dart';

/// Сторінка актора чи учасника знімальної групи: фільми й серіали з ним. Кольорові є на трекерах.
class PersonPage extends ConsumerWidget {
  const PersonPage({super.key, required this.person, required this.heroTag});

  final TmdbPerson person;
  final Object heroTag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    final works = filmographyProvider((id: person.id, crew: person.crew));
    final found = ref.watch(works);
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
                          child: PersonPhoto(url: person.photo),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(person.name, style: text.headlineMedium),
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
                              onPressed: () => ref.invalidate(works),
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
                final (:title, :role) = roles[index];
                return CatalogTile(
                  key: ValueKey((title.kind, title.id)),
                  title: title,
                  note: role,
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
