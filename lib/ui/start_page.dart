import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../search/title_group.dart';
import '../storage/library_store.dart';
import 'device.dart';
import 'home_page.dart';
import 'home_state.dart';
import 'kind_chips.dart';
import 'library_state.dart';
import 'motion.dart';
import 'poster_image.dart';
import 'random_page.dart';
import 'release_actions.dart';
import 'source_notice.dart';
import 'theme.dart';
import 'tiles.dart';
import 'wide_image.dart';

/// Головна: банер і ряди великих плиток.
class StartPage extends ConsumerStatefulWidget {
  const StartPage({super.key});

  @override
  ConsumerState<StartPage> createState() => _StartPageState();
}

class _StartPageState extends ConsumerState<StartPage> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(homeProvider);
    final kind = ref.watch(homeKindProvider);
    final all = home.value?.latest ?? const <TitleGroup>[];
    final latest = [
      for (final g in all)
        if (kind == null || g.kind == kind) g,
    ];
    final unfinished = [
      for (final e
          in ref.watch(libraryProvider).value?.unfinished ??
              const <WatchEntry>[])
        if (kind == null || e.group.kind == kind) e,
    ];
    final loading = home.isLoading || (home.value?.loading ?? false);

    return Scaffold(
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: ref.read(homeProvider.notifier).refresh,
            child: CustomScrollView(
              controller: _scroll,
              // Ряд нижче екрана має існувати, щоб пульт міг на нього перейти.
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: latest.isEmpty
                      ? SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              TileMetrics.of(
                                context,
                                tv: ref.watch(isTvProvider),
                              ).edge,
                              12,
                              16,
                              0,
                            ),
                            child: all.isEmpty
                                ? const SizedBox.shrink()
                                : const _HomeKinds(),
                          ),
                        )
                      : HomeBanner(scroll: _scroll),
                ),
                if (unfinished.isNotEmpty)
                  SliverToBoxAdapter(child: _ContinueRail(entries: unfinished)),
                for (final failure
                    in home.value?.failures ?? const <SourceReport>[])
                  SliverToBoxAdapter(child: SourceNotice(report: failure)),
                if (all.isEmpty && loading)
                  const SliverToBoxAdapter(
                    child: RailSkeleton(title: 'Новинки'),
                  )
                else if (all.isEmpty)
                  const SliverToBoxAdapter(child: _Empty())
                else if (latest.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(48),
                      child: Text(
                        'Серед новинок такого зараз немає',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  ),
                for (final k in TitleKind.values)
                  _rail(
                    'Нові ${k.plural.toLowerCase()}',
                    latest.where((g) => g.kind == k),
                  ),
                _rail(
                  'Нове в 4K',
                  latest.where((g) => g.quality == Quality.uhd4k),
                ),
                _rail(
                  'З українським дубляжем',
                  latest.where((g) => g.ukrainian == Ukrainian.dub),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
              ],
            ),
          ),
          _StatusBarShade(scroll: _scroll),
        ],
      ),
    );
  }

  Widget _rail(String title, Iterable<TitleGroup> groups) {
    final items = groups.take(20).toList();
    return SliverToBoxAdapter(
      child: items.isEmpty
          ? const SizedBox.shrink()
          : _PosterRail(
              // Після перемикання типу ряд з'являється наново.
              key: ValueKey(ref.watch(homeKindProvider)),
              title: title,
              groups: items,
            ),
    );
  }
}

/// Тло під годинником: інакше прокручений вміст накладається на нього.
class _StatusBarShade extends StatelessWidget {
  const _StatusBarShade({required this.scroll});

  final ScrollController scroll;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: 0,
    height: MediaQuery.paddingOf(context).top,
    child: IgnorePointer(
      child: AnimatedBuilder(
        animation: scroll,
        builder: (_, _) {
          final offset = scroll.hasClients ? scroll.offset : 0.0;
          return ColoredBox(
            color: AppColors.background.withValues(
              alpha: (offset / 80).clamp(0, 1),
            ),
          );
        },
      ),
    ),
  );
}

class _HomeKinds extends ConsumerWidget {
  const _HomeKinds();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    spacing: 8,
    children: [
      KindChips(
        selected: ref.watch(homeKindProvider),
        onSelected: ref.read(homeKindProvider.notifier).select,
      ),
      ActionChip(
        avatar: const Icon(Icons.casino_outlined, color: AppColors.accent),
        label: const Text('Рандом'),
        labelStyle: const TextStyle(
          color: AppColors.text,
          fontWeight: FontWeight.w700,
        ),
        tooltip: 'Випадковий фільм чи серіал',
        onPressed: () =>
            Navigator.of(context)
                .push<void>(fadeRoute(context, const RandomPage())),
      ),
    ],
  );
}

class _PosterRail extends ConsumerWidget {
  const _PosterRail({super.key, required this.title, required this.groups});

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

/// Великий горизонтальний блок на всю ширину екрана.
class HomeBanner extends ConsumerWidget {
  const HomeBanner({super.key, required this.scroll});

  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final edge = TileMetrics.of(context, tv: tv).edge;
    final size = MediaQuery.sizeOf(context);
    final tablet = size.width >= TileMetrics.tabletWidth;
    final top = MediaQuery.paddingOf(context).top;
    // Нижче має визирати перший ряд плиток.
    // Телефон боком нижчий за звичайний банер, а кнопки мають бути видимі.
    final height = tablet
        ? (size.height * 0.66).clamp(min<double>(340, size.height * 0.8), 640.0)
        : (size.width * 1.1).clamp(340.0, 520.0) + top;
    final kind = ref.watch(homeKindProvider);
    final found = ref.watch(bannerProvider).value;
    // Після перемикання попередній банер може бути вже не того типу.
    final banner = kind == null || found?.group.kind == kind ? found : null;
    final group = banner?.group;
    final wide = banner?.wide;

    return Stack(
      children: [
        Positioned.fill(
          // Інакше на дробовій межі з-під затемнення видно смужку зображення.
          bottom: 1,
          child: ClipRect(
            child: Parallax(
              scroll: scroll,
              factor: 0.35,
              child: CrossFade(
                milliseconds: 500,
                child: switch (group) {
                  null => const ColoredBox(color: AppColors.surface),
                  final group when wide != null => SlowZoom(
                    key: ValueKey(wide),
                    enabled: !tv,
                    child: RemoteImage(
                      url: wide,
                      cacheWidth: wideImageWidth,
                      placeholder: TitleColor(name: group.name),
                    ),
                  ),
                  final group => PosterBackdrop(
                    key: ValueKey(group.key),
                    group: group,
                  ),
                },
              ),
            ),
          ),
        ),
        const Positioned.fill(child: _BannerShade()),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Padding(
            padding: EdgeInsets.fromLTRB(edge, top + 12, edge, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const _HomeKinds(),
                if (group != null)
                  _BannerInfo(group: group, poster: wide == null),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Затемнення зверху й знизу, щоб текст читався на будь-якому зображенні.
class _BannerShade extends StatelessWidget {
  const _BannerShade();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0, 0.3, 0.55, 1],
        colors: [
          Color(0xB30B0D12),
          Color(0x1A0B0D12),
          Color(0x660B0D12),
          AppColors.background,
        ],
      ),
    ),
  );
}

class _BannerInfo extends ConsumerWidget {
  const _BannerInfo({required this.group, required this.poster});

  final TitleGroup group;

  /// Широкого зображення немає, тож поруч стоїть чіткий постер.
  final bool poster;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final text = Theme.of(context).textTheme;
    final tablet = MediaQuery.sizeOf(context).width >= TileMetrics.tabletWidth;
    final best = ref.pickRelease(group);
    final tag = 'banner/${group.key}';
    void open() => ref.openTitle(group, heroTag: tag);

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
          style: text.bodyMedium?.copyWith(color: AppColors.text),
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
                backgroundColor: const Color(0x4DFFFFFF),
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
    if (!poster) return info;
    final image = SizedBox(
      height: tablet ? (tv ? 220 : 300) : 200,
      child: GestureDetector(
        onTap: open,
        child: ImageHero(
          tag: tag,
          child: ClipRRect(
            borderRadius: tileRadius,
            child: AspectRatio(
              aspectRatio: 2 / 3,
              child: PosterImage(group: group),
            ),
          ),
        ),
      ),
    );
    return tablet
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 32,
            children: [
              image,
              Expanded(child: info),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Center(child: image),
              info,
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
