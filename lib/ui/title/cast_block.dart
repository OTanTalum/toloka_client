import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/title_group.dart';
import '../../sources/tmdb.dart';
import '../common/device.dart';
import '../common/motion.dart';
import '../common/poster_image.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../providers.dart';
import 'person_page.dart';

/// Актори та знімальна група з TMDB. Кого немає, той ряд не займає місця.
class PeopleBlock extends ConsumerWidget {
  const PeopleBlock({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _PeopleRail(
        title: 'Актори',
        people: ref.watch(castProvider(group)).value ?? const [],
      ),
      _PeopleRail(
        title: 'Знімальна група',
        people: ref.watch(crewProvider(group)).value ?? const [],
      ),
    ],
  );
}

class _PeopleRail extends ConsumerWidget {
  const _PeopleRail({required this.title, required this.people});

  final String title;
  final List<TmdbPerson> people;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (people.isEmpty) return const SizedBox.shrink();
    final tv = ref.watch(isTvProvider);
    const width = 112.0;
    return TileRail(
      title: title,
      itemCount: people.length,
      itemWidth: width,
      itemHeight: PosterTile.height(context, width, tv: tv),
      itemBuilder: (_, index) => _PersonTile(
        person: people[index],
        // Та сама людина може бути в обох рядах, а актор мати дві ролі.
        heroTag: '$title/$index/${people[index].id}',
      ),
    );
  }
}

class _PersonTile extends ConsumerWidget {
  const _PersonTile({required this.person, required this.heroTag});

  final TmdbPerson person;
  final Object heroTag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = Theme.of(context).textTheme.titleSmall;
    final role = person.role;
    return FocusableTile(
      label: [
        person.name,
        if (role != null) person.crew ? role : 'роль: $role',
      ].join(', '),
      onTap: () => Navigator.of(context).push<void>(
        fadeRoute(context, PersonPage(person: person, heroTag: heroTag)),
      ),
      builder: (_, focused) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: TileFrame(
              focused: focused,
              child: ImageHero(
                tag: heroTag,
                child: PersonPhoto(url: person.photo),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            person.name,
            maxLines: ref.watch(isTvProvider) ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          if (role != null)
            Text(
              role,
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
