import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../search/title_group.dart';
import '../storage/library_store.dart';
import 'device.dart';
import 'home_page.dart';
import 'home_state.dart';
import 'library_state.dart';
import 'poster_image.dart';
import 'release_actions.dart';
import 'source_notice.dart';
import 'theme.dart';
import 'tiles.dart';

/// Головна: банер і ряди великих плиток.
class StartPage extends ConsumerWidget {
  const StartPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final latest = home.value?.latest ?? const <TitleGroup>[];
    final unfinished =
        ref.watch(libraryProvider).value?.unfinished ?? const <WatchEntry>[];
    final loading = home.isLoading || (home.value?.loading ?? false);
    final banner =
        latest.where((g) => g.posterRelease.previewUrl != null).firstOrNull ??
        latest.firstOrNull;

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: ref.read(homeProvider.notifier).refresh,
        child: CustomScrollView(
          // Ряд нижче екрана має існувати, щоб пульт міг на нього перейти.
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (banner != null)
              SliverToBoxAdapter(child: HomeBanner(group: banner))
            else
              SliverToBoxAdapter(
                child: SizedBox(height: MediaQuery.paddingOf(context).top),
              ),
            if (unfinished.isNotEmpty)
              SliverToBoxAdapter(child: _ContinueRail(entries: unfinished)),
            for (final failure
                in home.value?.failures ?? const <SourceReport>[])
              SliverToBoxAdapter(child: SourceNotice(report: failure)),
            if (latest.isEmpty && loading) ...[
              const SliverToBoxAdapter(child: RailSkeleton(title: 'Новинки')),
            ] else if (latest.isEmpty)
              const SliverToBoxAdapter(child: _Empty()),
            _rail(ref, 'Новинки', latest),
            _rail(
              ref,
              'Нове в 4K',
              latest.where((g) => g.quality == Quality.uhd4k),
            ),
            _rail(
              ref,
              'З українським дубляжем',
              latest.where((g) => g.ukrainian == Ukrainian.dub),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }

  Widget _rail(WidgetRef ref, String title, Iterable<TitleGroup> groups) {
    final items = groups.take(20).toList();
    return SliverToBoxAdapter(
      child: items.isEmpty
          ? const SizedBox.shrink()
          : _PosterRail(title: title, groups: items),
    );
  }
}

class _PosterRail extends ConsumerWidget {
  const _PosterRail({required this.title, required this.groups});

  final String title;
  final List<TitleGroup> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final width = TileMetrics.of(context, tv: tv).poster;
    return TileRail(
      title: title,
      itemCount: groups.length,
      itemWidth: width,
      itemHeight: PosterTile.height(context, width, tv: tv),
      itemBuilder: (context, index) {
        final group = groups[index];
        final tag = '$title/${group.key}';
        return PosterTile(
          group: group,
          heroTag: tag,
          onTap: () => ref.openTitle(group, heroTag: tag),
        );
      },
    );
  }
}

class _ContinueRail extends ConsumerWidget {
  const _ContinueRail({required this.entries});

  final List<WatchEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = TileMetrics.of(context, tv: ref.watch(isTvProvider)).wide;
    return TileRail(
      title: 'Продовжити перегляд',
      itemCount: entries.length,
      itemWidth: width,
      itemHeight: width * 9 / 16,
      itemBuilder: (_, index) => WideTile(
        entry: entries[index],
        onTap: () => ref.resume(entries[index]),
      ),
    );
  }
}

class HomeBanner extends ConsumerWidget {
  const HomeBanner({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    final wide = MediaQuery.sizeOf(context).width >= TileMetrics.tabletWidth;
    final text = Theme.of(context).textTheme;
    final best = ref.pickRelease(group);
    final tag = 'banner/${group.key}';
    void open() => ref.openTitle(group, heroTag: tag);

    final poster = Hero(
      tag: tag,
      child: ClipRRect(
        borderRadius: tileRadius,
        child: AspectRatio(
          aspectRatio: 2 / 3,
          child: PosterImage(group: group),
        ),
      ),
    );
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          group.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: text.headlineMedium,
        ),
        const SizedBox(height: 8),
        Text(
          groupMeta(group),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            if (best != null)
              FilledButton.icon(
                autofocus: tv,
                onPressed: () => ref.watchRelease(group, best),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Дивитися'),
              ),
            FilledButton.icon(
              autofocus: tv && best == null,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0x33FFFFFF),
                foregroundColor: AppColors.text,
              ),
              onPressed: open,
              icon: const Icon(Icons.info_outline),
              label: const Text('Докладніше'),
            ),
          ],
        ),
      ],
    );
    return Stack(
      children: [
        Positioned.fill(child: PosterBackdrop(group: group)),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(metrics.edge, 24, metrics.edge, 8),
            child: wide
                ? Row(
                    spacing: 32,
                    children: [
                      SizedBox(height: metrics.heroHeight - 60, child: poster),
                      Expanded(child: info),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 16,
                    children: [
                      Center(
                        child: SizedBox(
                          height: metrics.heroHeight - 140,
                          child: GestureDetector(onTap: open, child: poster),
                        ),
                      ),
                      info,
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _Empty extends ConsumerWidget {
  const _Empty();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 96, 24, 24),
    child: Column(
      spacing: 16,
      children: [
        const Icon(
          Icons.movie_outlined,
          size: 56,
          color: AppColors.textSecondary,
        ),
        Text(
          'Тут з’являться новинки',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        FilledButton.icon(
          autofocus: ref.watch(isTvProvider),
          onPressed: () =>
              ref.read(homeTabProvider.notifier).open(HomeTab.search),
          icon: const Icon(Icons.search),
          label: const Text('Знайти фільм'),
        ),
      ],
    ),
  );
}
