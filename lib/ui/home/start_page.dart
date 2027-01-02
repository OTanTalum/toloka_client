import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/catalog.dart';
import '../../sources/tmdb.dart';
import '../../storage/library_store.dart';
import '../awards/awards_rail.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/kind_chips.dart';
import '../common/motion.dart';
import '../common/poster_image.dart';
import '../common/seen.dart';
import '../common/source_notice.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../common/wide_image.dart';
import '../library/library_state.dart';
import '../providers.dart';
import '../search/catalog_page.dart';
import '../title/release_actions.dart';
import 'history_picks.dart';
import 'history_picks_page.dart';
import 'home_page.dart';
import 'home_state.dart';
import 'latest_page.dart';
import 'latest_state.dart';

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
    final trends = {
      for (final k in TitleKind.values)
        k: ref.watch(catalogRailProvider(_trending(k))),
    };
    final hasTrends = trends.values.any((t) => t.value?.isNotEmpty ?? false);
    final trendsLoading = trends.values.any((t) => t.isLoading && !t.hasValue);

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
                            child: all.isEmpty && !hasTrends
                                ? const SizedBox.shrink()
                                : const _HomeKinds(),
                          ),
                        )
                      : HomeBanner(scroll: _scroll),
                ),
                if (unfinished.isNotEmpty)
                  SliverToBoxAdapter(child: _ContinueRail(entries: unfinished)),
                SliverToBoxAdapter(
                  key: ValueKey(('history', kind)),
                  child: _HistoryRail(kind: kind),
                ),
                for (final failure
                    in home.value?.failures ?? const <SourceReport>[])
                  SliverToBoxAdapter(child: SourceNotice(report: failure)),
                for (final k in TitleKind.values)
                  if (kind == null || kind == k)
                    SliverToBoxAdapter(
                      // Після перемикання типу ряд з'являється наново.
                      key: ValueKey(('trends', k, kind)),
                      child: _CatalogRail(
                        title: 'У тренді: ${k.plural.toLowerCase()}',
                        pageTitle: 'У тренді',
                        heroPrefix: 'trending',
                        query: _trending,
                        kind: k,
                      ),
                    ),
                if (all.isEmpty && loading)
                  const SliverToBoxAdapter(
                    child: RailSkeleton(title: 'Останні релізи'),
                  )
                else if (all.isEmpty) ...[
                  if (!hasTrends && !trendsLoading)
                    const SliverToBoxAdapter(child: _Empty()),
                ] else if (latest.isEmpty)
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
                  _rail(LatestSection.releases, latest, k),
                if (ref.watch(tmdbProvider) != null)
                  for (final genre in HomeGenre.values)
                    SliverToBoxAdapter(
                      key: ValueKey((genre, kind)),
                      child: _GenreRail(
                        genre: genre,
                        kind: kind ?? TitleKind.film,
                      ),
                    ),
                SliverToBoxAdapter(
                  key: ValueKey(('awards', kind)),
                  child: AwardsRail(kind: kind),
                ),
                _rail(LatestSection.uhd, latest, kind),
                _rail(LatestSection.dub, latest, kind),
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
              ],
            ),
          ),
          _StatusBarShade(scroll: _scroll),
        ],
      ),
    );
  }

  static CatalogQuery _trending(TitleKind kind) =>
      CatalogQuery(kind: kind, trending: true);

  /// Решта — на сторінці розділу.
  static const _railLength = 20;

  Widget _rail(
    LatestSection section,
    List<TitleGroup> latest,
    TitleKind? kind,
  ) {
    final groups = [
      for (final g in latest)
        if (section.has(g) && (kind == null || g.kind == kind)) g,
    ];
    final more = groups.length > _railLength || ref.watch(hasOlderProvider);
    return SliverToBoxAdapter(
      child: groups.isEmpty
          ? const SizedBox.shrink()
          : _PosterRail(
              // Після перемикання типу ряд з'являється наново.
              key: ValueKey(ref.watch(homeKindProvider)),
              title: section == LatestSection.releases && kind != null
                  ? '${section.title}: ${kind.plural.toLowerCase()}'
                  : section.title,
              groups: groups.take(_railLength).toList(),
              showSource: section.showSource,
              onMore: more
                  ? () => Navigator.of(context).push<void>(
                      fadeRoute(
                        context,
                        LatestPage(section: section, kind: kind),
                      ),
                    )
                  : null,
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
  Widget build(BuildContext context, WidgetRef ref) => KindChips(
    selected: ref.watch(homeKindProvider),
    onSelected: ref.read(homeKindProvider.notifier).select,
  );
}

class _PosterRail extends ConsumerWidget {
  const _PosterRail({
    super.key,
    required this.title,
    required this.groups,
    required this.showSource,
    this.onMore,
  });

  final String title;
  final List<TitleGroup> groups;

  /// Підписати, на якому трекері з'явилася роздача.
  final bool showSource;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final width = TileMetrics.of(context, tv: tv).poster;
    final sources = ref.watch(sourcesProvider);
    return TileRail(
      title: title,
      onMore: onMore,
      itemCount: groups.length,
      itemWidth: width,
      itemHeight: PosterTile.height(context, width, tv: tv),
      itemBuilder: (context, index) {
        final group = groups[index];
        final tag = '$title/${group.key}';
        return PosterTile(
          group: group,
          heroTag: tag,
          note: showSource ? sourceNames(sources, group) : null,
          onTap: () => ref.openTitle(group, heroTag: tag),
        );
      },
    );
  }
}

/// Добірка TMDB. Плитка сама з'ясовує, чи є фільм на трекерах.
class _CatalogRail extends ConsumerWidget {
  const _CatalogRail({
    required this.title,
    required this.pageTitle,
    required this.heroPrefix,
    required this.query,
    required this.kind,
  });

  final String title;

  /// Сторінка з повним списком має обидва типи.
  final String pageTitle;

  /// Той самий фільм може стояти в кількох рядах.
  final String heroPrefix;
  final CatalogQuery Function(TitleKind kind) query;
  final TitleKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = ref.watch(catalogRailProvider(query(kind)));
    final titles = found.value ?? const <TmdbTitle>[];
    if (titles.isEmpty) {
      return found.isLoading && !found.hasError
          ? RailSkeleton(title: title)
          : const SizedBox.shrink();
    }
    return _CatalogTiles(
      title: title,
      heroPrefix: heroPrefix,
      titles: titles,
      onMore: () => Navigator.of(context).push<void>(
        fadeRoute(
          context,
          CatalogPage(
            title: pageTitle,
            queries: {for (final k in TitleKind.values) k: query(k)},
            kind: kind,
          ),
        ),
      ),
    );
  }
}

/// Схоже на переглянуте. Без історії ряду немає.
class _HistoryRail extends ConsumerWidget {
  const _HistoryRail({required this.kind});

  final TitleKind? kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = ref.watch(historyPicksProvider);
    final titles = [
      for (final title in found.value?.titles ?? const <TmdbTitle>[])
        if (kind == null || title.kind == kind) title,
    ];
    if (titles.isEmpty) {
      return found.isLoading && !found.hasValue && !found.hasError
          ? const RailSkeleton(title: HistoryPicksPage.title)
          : const SizedBox.shrink();
    }
    return _CatalogTiles(
      title: HistoryPicksPage.title,
      heroPrefix: 'history',
      titles: titles.take(_StartPageState._railLength).toList(),
      onMore: () =>
          Navigator.of(context)
              .push<void>(fadeRoute(context, HistoryPicksPage(kind: kind))),
    );
  }
}

/// Ряд плиток каталогу, які питають трекери, лише коли їх видно.
class _CatalogTiles extends ConsumerWidget {
  const _CatalogTiles({
    required this.title,
    required this.heroPrefix,
    required this.titles,
    required this.onMore,
  });

  final String title;
  final String heroPrefix;
  final List<TmdbTitle> titles;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final width = TileMetrics.of(context, tv: tv).poster;
    return SeenBuilder(
      // Пульт переходить лише на плитку, яка вже існує.
      margin: tv ? 200 : 0,
      builder: (context, _, seen) => TileRail(
        title: title,
        onMore: onMore,
        itemCount: titles.length,
        itemWidth: width,
        itemHeight: PosterTile.height(context, width, tv: tv),
        cacheExtent: CatalogGrid.cacheExtent(tv: tv),
        itemBuilder: (_, index) => seen
            ? CatalogTile(
                key: ValueKey(titles[index].id),
                title: titles[index],
                heroPrefix: heroPrefix,
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

/// Черга TMDB спершу виконує найновіші запити, тож ці ряди затримали б банер
/// і тренди. Тому кожен вантажиться, лише коли до нього вже недалеко.
class _GenreRail extends ConsumerWidget {
  const _GenreRail({required this.genre, required this.kind});

  final HomeGenre genre;
  final TitleKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SeenBuilder(
    // Пульт перестрибнув би ряд, який ще не завантажився.
    margin: ref.watch(isTvProvider) ? 1200 : 600,
    builder: (_, _, near) => near
        ? _CatalogRail(
            title: genre.title,
            pageTitle: genre.title,
            heroPrefix: genre.name,
            query: genre.query,
            kind: kind,
          )
        : RailSkeleton(title: genre.title, animated: false),
  );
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
                backgroundColor: tv
                    ? AppColors.surfaceHigh
                    : const Color(0x4DFFFFFF),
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
