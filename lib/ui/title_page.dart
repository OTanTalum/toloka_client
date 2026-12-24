import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../search/title_group.dart';
import 'device.dart';
import 'formatting.dart';
import 'library_state.dart';
import 'poster_image.dart';
import 'providers.dart';
import 'release_actions.dart';
import 'screenshots.dart';
import 'theme.dart';
import 'tiles.dart';

/// Сторінка фільму: постер, «Дивитися» та всі роздачі.
class TitlePage extends ConsumerWidget {
  const TitlePage({
    super.key,
    required this.group,
    required this.heroTag,
    this.complete = false,
  });

  final TitleGroup group;
  final Object heroTag;

  /// Список роздач уже повний, шукати решту не треба.
  final bool complete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = complete ? null : ref.watch(titleReleasesProvider(group));
    final current = found?.value ?? group;
    final metrics = TileMetrics.of(context, tv: ref.watch(isTvProvider));
    final wide = MediaQuery.sizeOf(context).width >= TileMetrics.tabletWidth;
    final best = ref.pickRelease(current);

    final poster = Hero(
      tag: heroTag,
      child: ClipRRect(
        borderRadius: tileRadius,
        child: AspectRatio(
          aspectRatio: 2 / 3,
          child: PosterImage(group: group),
        ),
      ),
    );
    final releases = [
      ScreenshotsBlock(group: group),
      Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 12),
        child: Semantics(
          header: true,
          child: Text(
            'Усі роздачі: ${current.releases.length}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
      ),
      if (found?.isLoading ?? false)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
            'Шукаємо інші роздачі…',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      for (final release in current.releases)
        Padding(
          key: ValueKey((release.source, release.id)),
          padding: const EdgeInsets.only(bottom: 8),
          child: ReleaseRow(
            group: current,
            release: release,
            recommended: release == best,
          ),
        ),
    ];

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: metrics.heroHeight,
            child: PosterBackdrop(group: group, wide: true),
          ),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                metrics.edge,
                // Висоту панелі вже враховує SafeArea.
                8,
                metrics.edge,
                32,
              ),
              children: wide
                  ? [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 32,
                        children: [
                          SizedBox(width: metrics.poster * 1.3, child: poster),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _Info(group: current, best: best),
                                ...releases,
                              ],
                            ),
                          ),
                        ],
                      ),
                    ]
                  : [
                      Center(
                        child: SizedBox(
                          width: metrics.poster * 1.25,
                          child: poster,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _Info(group: current, best: best),
                      ...releases,
                    ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Info extends ConsumerWidget {
  const _Info({required this.group, required this.best});

  final TitleGroup group;
  final Release? best;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    // На телефоні рамка фокуса лише заважала б.
    final tv = ref.watch(isTvProvider);
    final library = ref.watch(libraryProvider).value ?? const LibraryState();
    final entry = library.resumeFor(group);
    final favorite = library.isFavorite(group);
    final best = this.best;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(group.name, style: text.headlineMedium),
        if (group.originalName case final original?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              original,
              style: text.titleMedium?.copyWith(color: AppColors.textSecondary),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          groupMeta(group),
          style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            if (entry != null)
              FilledButton.icon(
                autofocus: tv,
                onPressed: () => ref.resume(entry),
                icon: const Icon(Icons.play_arrow),
                label: Text('Продовжити з ${formatPosition(entry.position)}'),
              )
            else if (best != null)
              FilledButton.icon(
                autofocus: tv,
                onPressed: () => ref.watchRelease(group, best),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Дивитися'),
              ),
            FilledButton.icon(
              autofocus: tv && entry == null && best == null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.surfaceHigh,
                foregroundColor: AppColors.text,
              ),
              onPressed: () =>
                  ref.read(libraryProvider.notifier).toggleFavorite(group),
              icon: Icon(favorite ? Icons.bookmark : Icons.bookmark_border),
              label: Text(favorite ? 'В обраному' : 'В обране'),
            ),
          ],
        ),
        if (entry == null && best?.seeders == 0)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Зараз ніхто не роздає цей фільм, тож перегляд може не початися.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
      ],
    );
  }
}

/// Одна роздача. Дотик вмикає її, решта дій — у меню.
class ReleaseRow extends ConsumerWidget {
  const ReleaseRow({
    super.key,
    required this.group,
    required this.release,
    this.recommended = false,
  });

  final TitleGroup group;
  final Release release;

  /// Саме її вмикає кнопка «Дивитися».
  final bool recommended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canWatch = ref.canWatch(release);
    final source = ref
        .watch(sourcesProvider)
        .where((s) => s.id == release.source)
        .firstOrNull;
    final heading = [
      release.quality?.label ?? 'Якість невідома',
      ?release.ukrainian?.label,
      if (release.seasons case final seasons?) formatSeasons(seasons),
    ].join(' · ');
    final details = [
      if (release.sizeBytes != null) formatSize(release.sizeBytes),
      if (release.seeders case final seeders?) 'роздають: $seeders',
      if (release.addedOn != null) formatDate(release.addedOn),
      source?.displayName ?? release.source,
    ].join(' · ');
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: tileRadius,
        side: recommended
            ? const BorderSide(color: AppColors.accent, width: 1.5)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              focusColor: AppColors.surfaceHigh,
              onTap: canWatch
                  ? () => ref.watchRelease(group, release)
                  : () => ref.openSourcePage(release),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(
                      canWatch ? Icons.play_circle_outline : Icons.open_in_new,
                      color: recommended
                          ? AppColors.accent
                          : AppColors.textSecondary,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(
                            heading,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(details),
                          Text(
                            release.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Інші дії',
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              if (canWatch)
                PopupMenuItem(
                  value: () => ref.showMagnet(release),
                  child: const Text('Magnet'),
                ),
              PopupMenuItem(
                value: () => ref.openSourcePage(release),
                child: const Text('Відкрити сторінку'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
