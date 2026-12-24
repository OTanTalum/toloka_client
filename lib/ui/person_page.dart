import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../sources/tmdb.dart';
import 'cast_block.dart';
import 'device.dart';
import 'motion.dart';
import 'poster_image.dart';
import 'providers.dart';
import 'release_actions.dart';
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
                          'Кольорові можна дивитися, сірих немає на трекерах.',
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
              itemBuilder: (_, index) => _RoleTile(
                key: ValueKey((roles[index].title.kind, roles[index].title.id)),
                role: roles[index],
                autofocus: tv && index == 0,
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}

class _RoleTile extends ConsumerWidget {
  const _RoleTile({super.key, required this.role, required this.autofocus});

  static const _grey = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  final TmdbRole role;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = role.title;
    final state = ref.watch(availabilityProvider(CatalogRequest(title)));
    final group = state.value;
    final checking = state.isLoading && !state.hasValue && !state.hasError;
    final missing = state.hasValue && group == null;
    final tag = 'person/${title.kind.name}/${title.id}';
    final style = Theme.of(context).textTheme.titleSmall;
    final name = missing ? AppColors.textSecondary : AppColors.text;
    final details = [
      if (title.year case final year?) '$year',
      if (title.kind == TitleKind.series) title.kind.label,
      ?role.character,
    ].join(' · ');

    final placeholder = TitlePlaceholder(name: title.title);
    final image = switch (title.artwork.poster) {
      null => placeholder,
      final url => RemoteImage(
        url: url,
        cacheWidth: 500,
        placeholder: placeholder,
      ),
    };
    return FocusableTile(
      autofocus: autofocus,
      label: [
        title.title,
        if (details.isNotEmpty) details,
        if (checking)
          'перевіряємо наявність'
        else if (missing)
          'немає на трекерах'
        else if (group == null)
          'наявність невідома, натисніть, щоб перевірити',
      ].join(', '),
      onTap: group != null
          ? () => ref.openTitle(group, heroTag: tag)
          : state.hasError
          ? () => ref.invalidate(availabilityProvider(CatalogRequest(title)))
          : null,
      builder: (_, focused) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: TileFrame(
              focused: focused,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (group != null)
                    ImageHero(tag: tag, child: image)
                  else if (missing)
                    Opacity(
                      opacity: 0.45,
                      child: ColorFiltered(colorFilter: _grey, child: image),
                    )
                  else
                    Opacity(opacity: 0.7, child: image),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: switch (group?.quality) {
                      final quality? => TileBadge(quality.label),
                      _ when checking => const TileBadge('Перевіряємо…'),
                      _ when missing => const TileBadge('Немає'),
                      _ when group == null => const TileBadge('Не перевірено'),
                      _ => const SizedBox.shrink(),
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title.title,
            maxLines: ref.watch(isTvProvider) ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: style?.copyWith(color: name),
          ),
          Text(
            details,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}
