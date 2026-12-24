import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/title_group.dart';
import '../sources/tmdb.dart';
import 'device.dart';
import 'person_page.dart';
import 'poster_image.dart';
import 'providers.dart';
import 'theme.dart';
import 'tiles.dart';

/// Актори фільму з TMDB. Якщо їх немає, блок не займає місця.
class CastBlock extends ConsumerWidget {
  const CastBlock({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cast = ref.watch(castProvider(group)).value ?? const <TmdbActor>[];
    if (cast.isEmpty) return const SizedBox.shrink();
    final tv = ref.watch(isTvProvider);
    const width = 112.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 12),
          child: Semantics(
            header: true,
            child: Text(
              'Актори',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        SizedBox(
          height: PosterTile.height(context, width, tv: tv),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: cast.length,
            separatorBuilder: (_, _) => const SizedBox(width: TileMetrics.gap),
            itemBuilder: (context, index) => SizedBox(
              width: width,
              child: _ActorTile(actor: cast[index]),
            ),
          ),
        ),
      ],
    );
  }
}

class _ActorTile extends ConsumerWidget {
  const _ActorTile({required this.actor});

  final TmdbActor actor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = Theme.of(context).textTheme.titleSmall;
    final character = actor.character;
    return FocusableTile(
      label: [actor.name, if (character != null) 'роль: $character'].join(', '),
      onTap: () => Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => PersonPage(actor: actor))),
      builder: (_, focused) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: TileFrame(
              focused: focused,
              child: PersonPhoto(url: actor.photo),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            actor.name,
            maxLines: ref.watch(isTvProvider) ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          if (character != null)
            Text(
              character,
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

class PersonPhoto extends StatelessWidget {
  const PersonPhoto({super.key, required this.url});

  final Uri? url;

  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(
      color: AppColors.surfaceHigh,
      child: Center(
        child: Icon(Icons.person, size: 48, color: AppColors.textSecondary),
      ),
    );
    final url = this.url;
    return url == null
        ? placeholder
        : RemoteImage(url: url, cacheWidth: 420, placeholder: placeholder);
  }
}
