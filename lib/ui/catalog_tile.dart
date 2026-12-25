import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../search/title_group.dart';
import '../sources/tmdb.dart';
import 'device.dart';
import 'motion.dart';
import 'poster_image.dart';
import 'providers.dart';
import 'release_actions.dart';
import 'theme.dart';
import 'tiles.dart';

/// Плитка фільму з каталогу TMDB. Кольоровий є на трекерах і відкривається,
/// сірий із замком — ні. Перевіряє наявність, доки стоїть на екрані.
class CatalogTile extends ConsumerWidget {
  const CatalogTile({
    super.key,
    required this.title,
    required this.heroPrefix,
    this.note,
    this.autofocus = false,
    this.found,
    this.searching = false,
    this.complete = false,
  });

  final TmdbTitle title;

  /// Уже знайдені роздачі: перевіряти трекери не треба.
  final TitleGroup? found;

  /// Трекери ще шукають за назвою, і [found] може з'явитися.
  final bool searching;

  /// Чи має [found] усі роздачі.
  final bool complete;

  /// Відрізняє ту саму плитку в різних блоках однієї сторінки.
  final String heroPrefix;

  /// Дописується після року, наприклад роль актора.
  final String? note;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final availability = availabilityProvider(CatalogRequest(title));
    // Доки йде спільний пошук, окремий запит на кожну плитку зайвий.
    final state = found != null
        ? AsyncData(found)
        : searching
        ? const AsyncLoading<TitleGroup?>()
        : ref.watch(availability);
    final group = state.value;
    // Після «Перевірити ще раз» попередня відповідь уже нічого не каже.
    final checking = state.isLoading;
    final missing = !checking && state.hasValue && group == null;
    final tag = '$heroPrefix/${title.kind.name}/${title.id}';
    final style = Theme.of(context).textTheme.titleSmall;
    final name = missing ? AppColors.textSecondary : AppColors.text;
    final details = [
      if (title.year case final year?) '$year',
      if (title.kind == TitleKind.series) title.kind.label,
      ?note,
    ].join(' · ');

    final placeholder = TitlePlaceholder(name: title.title);
    final image = switch (title.artwork.poster) {
      null when group != null => PosterImage(group: group),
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
          'торенту немає'
        else if (group == null)
          'наявність невідома, натисніть, щоб перевірити',
      ].join(', '),
      onTap: group != null
          ? () => ref.openTitle(
              group,
              heroTag: tag,
              complete: found != null && complete,
            )
          : missing
          ? () => _explainLock(context, ref)
          : state.hasError
          ? () => ref.invalidate(availability)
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
                    LockedImage(child: image)
                  else
                    Opacity(opacity: 0.7, child: image),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: switch (group) {
                      final group? => GroupBadges(group: group),
                      _ when checking => const TileBadge('Перевіряємо…'),
                      _ when !missing => const TileBadge('Не перевірено'),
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

  Future<void> _explainLock(BuildContext context, WidgetRef ref) async {
    final again = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title.title),
        content: const Text('На підключених трекерах торенту ще немає.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрити'),
          ),
          FilledButton(
            autofocus: ref.read(isTvProvider),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Перевірити ще раз'),
          ),
        ],
      ),
    );
    if (again != true || !context.mounted) return;
    await ref.read(availabilityFinderProvider).forget(title);
    if (context.mounted) {
      ref.invalidate(availabilityProvider(CatalogRequest(title)));
    }
  }
}

/// Сіре зображення із замком: торенту немає.
class LockedImage extends StatelessWidget {
  const LockedImage({super.key, this.iconSize = 28, required this.child});

  static const _grey = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  final double iconSize;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Opacity(
        opacity: 0.45,
        child: ColorFiltered(colorFilter: _grey, child: child),
      ),
      Center(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: Color(0xCC0B0D12),
            shape: BoxShape.circle,
          ),
          child: Padding(
            padding: EdgeInsets.all(iconSize * 0.42),
            child: Icon(Icons.lock, size: iconSize, color: AppColors.text),
          ),
        ),
      ),
    ],
  );
}
