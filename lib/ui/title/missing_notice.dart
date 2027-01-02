import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/release_source.dart';
import '../../sources/tmdb.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/film_strip.dart';
import '../common/formatting.dart';
import '../common/poster_image.dart';
import '../common/theme.dart';
import '../library/waiting_state.dart';
import '../providers.dart';

/// Постер фільму з каталогу: такий самий, як на плитці. Коли роздач немає,
/// він сірий із замком.
class DetailPoster extends ConsumerWidget {
  const DetailPoster({super.key, required this.title, this.found});

  final TmdbTitle title;
  final TitleGroup? found;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = CatalogRequest(title);
    final availability = ref.watch(detailAvailabilityProvider(request));
    final dates = ref.watch(releaseDatesProvider(request)).value;
    final found = this.found;
    final poster = found != null && title.artwork.poster == null
        ? PosterImage(group: found)
        : CatalogPoster(title: title);
    if (found != null) return poster;
    // Доки невідомо, замок був би передчасним.
    if (availability.isLoading || availability.hasError) return poster;
    return ColoredBox(
      // Інакше крізь блідий постер видно тло сторінки.
      color: AppColors.background,
      child: LockedImage(
        reason: MissingReason.of(title, dates, DateTime.now()).label,
        child: poster,
      ),
    );
  }
}

/// Пояснення замість кнопки «Дивитися»: чому фільм не подивитися і що далі.
class MissingNotice extends ConsumerWidget {
  const MissingNotice({super.key, required this.title});

  final TmdbTitle title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = CatalogRequest(title);
    final availability = ref.watch(detailAvailabilityProvider(request));
    final dates = ref.watch(releaseDatesProvider(request)).value;
    final checking = availability.isLoading;
    final waiting = ref.watch(waitingProvider).value?.contains(title) ?? false;
    final tv = ref.watch(isTvProvider);
    final (heading, text) = checking
        ? ('Перевіряємо трекери…', null)
        : switch (availability.error) {
            null => ('Подивитися поки не можна', _reason(dates)),
            SourceException(status: SourceStatus.authRequired) => (
              'Наявність невідома',
              'Щоб перевірити, увійдіть у трекер у «Налаштуваннях».',
            ),
            _ => (
              'Наявність невідома',
              'Трекер не відповів або показав не все. Спробуйте ще раз.',
            ),
          };
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          DecoratedBox(
            decoration: const BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: tileRadius,
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    spacing: 10,
                    children: [
                      Icon(checking ? Icons.search : Icons.lock),
                      Expanded(
                        child: Text(
                          heading,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  if (text != null) Text(text),
                ],
              ),
            ),
          ),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                autofocus: tv,
                onPressed: () =>
                    ref.read(waitingProvider.notifier).toggle(title),
                icon: Icon(
                  waiting
                      ? Icons.notifications_active
                      : Icons.notifications_none,
                ),
                label: Text(
                  waiting ? 'Чекаю на цей фільм' : 'Повідомити, коли з’явиться',
                ),
              ),
              OutlinedButton(
                onPressed: checking
                    ? null
                    : () async {
                        await ref
                            .read(availabilityFinderProvider)
                            .forget(title);
                        if (context.mounted) {
                          ref.invalidate(detailScanProvider(catalogKey(request)));
                        }
                      },
                child: const Text('Перевірити ще раз'),
              ),
            ],
          ),
          if (waiting)
            const Text(
              'Фільм є в розділі «Моє». Трекери перевіряються, доки '
              'застосунок відкрито.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }

  String _reason(ReleaseDates? dates) {
    const none = 'Не знайшли торентів у підключених джерелах. На сайті може бути лише онлайн-перегляд.';
    final digital = dates?.digital;
    return [
      switch (MissingReason.of(title, dates, DateTime.now())) {
        MissingReason.upcoming =>
          'Вийде ${formatDate(dates?.cinema ?? title.released)}.',
        MissingReason.cinema => 'Іде в кіно з ${formatDate(dates!.cinema)}.',
        MissingReason.none => null,
      },
      if (digital != null && digital.isAfter(DateTime.now()))
        'Онлайн — з ${formatDate(digital)}.',
      none,
    ].nonNulls.join(' ');
  }
}
