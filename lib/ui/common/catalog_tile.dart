import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/tmdb.dart';
import '../providers.dart';
import '../title/release_actions.dart';
import '../title/title_page.dart';
import 'device.dart';
import 'motion.dart';
import 'poster_image.dart';
import 'theme.dart';
import 'tiles.dart';

/// Плитка фільму з каталогу TMDB. Кольоровий є на трекерах і відкривається,
/// сірий із замком і причиною — ні. Перевіряє наявність, доки стоїть на екрані.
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
    this.onFound,
  });

  final TmdbTitle title;

  /// Уже знайдені роздачі: перевіряти трекери не треба.
  final TitleGroup? found;

  /// Трекери ще шукають за назвою, і [found] може з'явитися.
  final bool searching;

  /// Чи має [found] усі роздачі.
  final bool complete;

  /// Плитка сама знайшла роздачі, яких не було в [found].
  final ValueChanged<TitleGroup>? onFound;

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
    if (onFound case final onFound? when found == null && !searching) {
      ref.listen(availability, (_, next) {
        if (next.value case final group?) onFound(group);
      });
    }
    final group = state.value;
    // Після «Перевірити ще раз» попередня відповідь уже нічого не каже.
    final checking = state.isLoading;
    final missing = !checking && state.hasValue && group == null;
    final reason = missing
        ? MissingReason.of(
            title,
            ref.watch(releaseDatesProvider(CatalogRequest(title))).value,
            DateTime.now(),
          )
        : null;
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
        else if (reason != null)
          'подивитися не можна: ${reason.label.toLowerCase()}'
        else if (group == null)
          'наявність невідома',
      ].join(', '),
      onTap: group != null
          ? () => ref.openTitle(
              group,
              heroTag: tag,
              complete: found != null && complete,
            )
          : () {
              // Сторінка перевірить ще раз.
              if (state.hasError) {
                unawaited(
                  ref.read(availabilityFinderProvider).forget(title).then((_) {
                    if (context.mounted) ref.invalidate(availability);
                  }),
                );
              }
              Navigator.of(context).push<void>(
                fadeRoute(
                  context,
                  CatalogTitlePage(title: title, heroTag: tag),
                ),
              );
            },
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
                  else if (reason != null)
                    LockedImage(reason: reason.label, child: image)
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
}

/// Сіре зображення із замком: торенту немає. Причина — смугою внизу.
class LockedImage extends StatelessWidget {
  const LockedImage({
    super.key,
    this.iconSize = 28,
    this.reason,
    required this.child,
  });

  static const _grey = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  final double iconSize;
  final String? reason;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Opacity(
        opacity: 0.45,
        child: ColorFiltered(colorFilter: _grey, child: child),
      ),
      if (reason case final reason?)
        Align(
          alignment: Alignment.bottomCenter,
          child: ColoredBox(
            color: AppColors.text,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 5,
                children: [
                  const Icon(Icons.lock, size: 15, color: AppColors.background),
                  Flexible(
                    child: Text(
                      reason,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.background,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        )
      else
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
