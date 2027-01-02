import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/tmdb.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../common/formatting.dart';
import '../common/motion.dart';
import '../common/poster_image.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../library/library_state.dart';
import '../providers.dart';
import '../together/room_providers.dart';
import 'cast_block.dart';
import 'detail_status.dart';
import 'missing_notice.dart';
import 'overview_block.dart';
import 'quality_sheet.dart';
import 'recommendations_block.dart';
import 'release_actions.dart';
import 'screenshots.dart';

/// Сторінка фільму з каталогу, наявність якого ще невідома або якого немає
/// на трекерах. Щойно роздача знайдеться, стає звичайною.
class CatalogTitlePage extends ConsumerStatefulWidget {
  const CatalogTitlePage({
    super.key,
    required this.title,
    required this.heroTag,
  });

  final TmdbTitle title;
  final Object heroTag;

  @override
  ConsumerState<CatalogTitlePage> createState() => _CatalogTitlePageState();
}

class _CatalogTitlePageState extends ConsumerState<CatalogTitlePage> {
  /// Одна на всю сторінку: за нею запитуються опис, актори й зображення,
  /// а нова група на кожну відповідь трекера завантажувала б їх знову.
  late final _card = TitleGroup.unreleased(
    names: [
      widget.title.title,
      if (widget.title.original != widget.title.title) widget.title.original,
    ],
    year: widget.title.year,
    kind: widget.title.kind,
  );

  TitleGroup? _found;

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final availability = ref.watch(
      detailAvailabilityProvider(CatalogRequest(title)),
    );
    // Під час повторної перевірки вже знайдене лишається на екрані.
    if (!availability.isLoading) _found = availability.value;
    final found = _found;
    return TitlePage(
      group: found ?? _card,
      card: _card,
      heroTag: widget.heroTag,
      catalogTitle: title,
      complete: found == null,
      missing: found == null ? title : null,
    );
  }
}

/// Сторінка фільму: постер, «Дивитися» та всі роздачі.
class TitlePage extends ConsumerStatefulWidget {
  const TitlePage({
    super.key,
    required this.group,
    required this.heroTag,
    this.complete = false,
    this.missing,
    this.catalogTitle,
    this.card,
  });

  final TitleGroup group;

  /// Група, за якою запитуються опис, актори й зображення, коли [group]
  /// змінюється під час пошуку роздач. null — [group] стала.
  final TitleGroup? card;
  final Object heroTag;
  final TmdbTitle? catalogTitle;

  /// Список роздач уже повний, шукати решту не треба.
  final bool complete;

  /// Фільм, роздач якого немає: замість «Дивитися» буде пояснення.
  final TmdbTitle? missing;

  @override
  ConsumerState<TitlePage> createState() => _TitlePageState();
}

class _TitlePageState extends ConsumerState<TitlePage> {
  /// null — людина ще не вибирала сезону.
  int? _season;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TitlePage(:heroTag, :missing) = widget;
    final group = widget.card ?? widget.group;
    final title = widget.catalogTitle;
    final DetailKey lookup = title == null
        ? (catalog: null, seed: group)
        : catalogKey(CatalogRequest(title));
    final scan = ref.watch(detailScanProvider(lookup)).value;
    final current = scan?.group ?? widget.group;
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    final wide = MediaQuery.sizeOf(context).width >= TileMetrics.tabletWidth;
    final seasons = current.kind == TitleKind.series
        ? current.seasonNumbers
        : const <int>[];
    final resumed = (ref.watch(libraryProvider).value ?? const LibraryState())
        .resumeFor(current)
        ?.release
        .seasons
        ?.first;
    // Спершу сезон, на якому зупинився перегляд, інакше перший.
    final season = [
      _season,
      resumed,
      seasons.firstOrNull,
    ].nonNulls.where(seasons.contains).firstOrNull;
    final best = ref.pickRelease(current, season: season);
    final shown = season == null
        ? current.releases
        : [
            ...current.releasesOf(season),
            // Сезон не вказано, тож він може бути будь-яким.
            ...current.releases.where((r) => r.seasons == null),
          ];

    final poster = ImageHero(
      tag: heroTag,
      child: ClipRRect(
        borderRadius: tileRadius,
        child: AspectRatio(
          aspectRatio: 2 / 3,
          child: title == null
              ? PosterImage(group: group)
              : DetailPoster(
                  title: title,
                  found: missing == null ? widget.group : null,
                ),
        ),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Info(
          group: current,
          lookup: lookup,
          catalog: group,
          best: best,
          choices: ref.qualityChoices(current, season: season),
          missing: missing,
        ),
        if (missing != null) SourceProgress(lookup: lookup),
        if (seasons.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Wrap(
              spacing: 8,
              children: [
                for (final number in seasons)
                  ChoiceChip(
                    label: Text('Сезон $number'),
                    selected: number == season,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _season = number),
                  ),
              ],
            ),
          ),
      ],
    );
    final releases = [
      Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 12),
        child: Semantics(
          header: true,
          child: Text(
            seasons.length > 1
                ? 'Роздачі сезону $season: ${shown.length}'
                : 'Усі роздачі: ${shown.length}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
      ),
      if (scan == null || scan.reports.any((s) => s.status == SourceStatus.pending))
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
            'Шукаємо інші роздачі…',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      for (final release in shown)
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
            child: _FadingBackdrop(
              scroll: _scroll,
              height: metrics.heroHeight,
              child: PosterBackdrop(group: group, wide: true),
            ),
          ),
          SafeArea(
            bottom: false,
            child: ListView(
              controller: _scroll,
              // Висоту панелі вже враховує SafeArea.
              padding: const EdgeInsets.only(top: 8, bottom: 32),
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: metrics.edge),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 32,
                          children: [
                            SizedBox(
                              width: metrics.poster * (tv ? 1 : 1.3),
                              child: poster,
                            ),
                            Expanded(child: info),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 20,
                          children: [
                            Center(
                              child: SizedBox(
                                width: metrics.poster * 1.25,
                                child: poster,
                              ),
                            ),
                            info,
                          ],
                        ),
                ),
                // Ряди гортаються від краю до краю екрана.
                ScreenshotsBlock(group: title == null ? group : current),
                PeopleBlock(group: group),
                RecommendationsBlock(group: group, instead: missing != null),
                if (missing == null)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: metrics.edge),
                    child: SourceProgress(lookup: lookup),
                  ),
                if (missing == null)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: metrics.edge),
                    child: Cascade(
                      // Роздачі вибраного сезону випливають наново. Сезон,
                      // який змінився сам під час пошуку, — ні.
                      // На телевізорі вони мають утримати фокус.
                      key: tv ? null : ValueKey(_season),
                      enabled: !tv,
                      builder: (_, item) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (index, row) in releases.indexed)
                            KeyedSubtree(key: row.key, child: item(index, row)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Тло під час прокручування від'їжджає повільніше за вміст і гасне.
class _FadingBackdrop extends StatelessWidget {
  const _FadingBackdrop({
    required this.scroll,
    required this.height,
    required this.child,
  });

  final ScrollController scroll;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Parallax(scroll: scroll, factor: -0.3, child: child),
        AnimatedBuilder(
          animation: scroll,
          builder: (_, _) => ColoredBox(
            color: AppColors.background.withValues(
              alpha: scroll.hasClients
                  ? (scroll.offset / height).clamp(0, 1)
                  : 0,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Info extends ConsumerWidget {
  const _Info({
    required this.group,
    required this.catalog,
    required this.lookup,
    required this.best,
    required this.choices,
    required this.missing,
  });

  final TitleGroup group;

  /// Група, з якою відкрито сторінку. На відміну від [group], вона не
  /// змінюється під час пошуку роздач, тож назва не стрибає, а опис не
  /// запитується знову.
  final TitleGroup catalog;
  final DetailKey lookup;
  final Release? best;

  /// Найкраща роздача кожної якості.
  final List<Release> choices;
  final TmdbTitle? missing;

  /// «Дивитися · 4K · 24,0 ГБ». Розмір серіалу — це весь сезон, а не серія,
  /// тож на кнопці його немає.
  String _watchLabel(Release release) => [
    'Дивитися',
    ?release.quality?.label,
    if (group.kind == TitleKind.film && release.sizeBytes != null)
      formatSize(release.sizeBytes),
  ].join(' · ');

  Future<void> _chooseQuality(
    BuildContext context,
    WidgetRef ref,
    Release? current,
  ) async {
    final chosen = await showQualitySheet(
      context,
      choices: choices,
      current: current,
    );
    if (chosen == null || !context.mounted) return;
    await ref.watchRelease(group, chosen);
  }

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
        Text(catalog.name, style: text.headlineMedium),
        if (catalog.originalName case final original?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              original,
              style: text.titleMedium?.copyWith(color: AppColors.textSecondary),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              groupMeta(group),
              style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
            ),
            RatingLine(lookup: lookup, series: group.kind == TitleKind.series),
          ],
        ),
        if (missing case final title?)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: MissingNotice(title: title),
          ),
        GenresBlock(group: catalog),
        if (missing == null) ...[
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
                  label: Text(_watchLabel(best)),
                ),
              if (ref.watch(roomServerProvider).value != null &&
                  (entry != null || best != null))
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.surfaceHigh,
                    foregroundColor: AppColors.text,
                  ),
                  onPressed: () => entry != null
                      ? ref.resume(entry, together: true)
                      : ref.watchRelease(group, best!, together: true),
                  icon: const Icon(Icons.group_add_outlined),
                  label: const Text('Дивитися разом'),
                ),
              if (choices.length > 1)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.surfaceHigh,
                    foregroundColor: AppColors.text,
                  ),
                  onPressed: () =>
                      _chooseQuality(context, ref, entry?.release ?? best),
                  icon: const Icon(Icons.tune),
                  label: const Text('Інша якість'),
                ),
              FilledButton.icon(
                autofocus: tv && entry == null && best == null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.surfaceHigh,
                  foregroundColor: AppColors.text,
                ),
                onPressed: () =>
                    ref.read(libraryProvider.notifier).toggleFavorite(group),
                icon: AnimatedSwitcher(
                  duration: motion(context, 250),
                  switchInCurve: Curves.easeOutBack,
                  transitionBuilder: (child, animation) =>
                      ScaleTransition(scale: animation, child: child),
                  child: Icon(
                    favorite ? Icons.bookmark : Icons.bookmark_border,
                    key: ValueKey(favorite),
                  ),
                ),
                label: Text(favorite ? 'В обраному' : 'В обране'),
              ),
            ],
          ),
        ],
        if (entry == null && best?.seeders == 0)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Зараз ніхто не роздає цей фільм, тож перегляд може не початися.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
        OverviewBlock(group: catalog),
        KeywordsBlock(group: catalog),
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
            child: FocusFrame(
              child: InkWell(
                onTap: canWatch
                    ? () => ref.watchRelease(group, release)
                    : !release.sourceUrl.isScheme('https') ? null : () => ref.openSourcePage(release),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  child: Row(
                    spacing: 12,
                    children: [
                      Icon(
                        canWatch
                            ? Icons.play_circle_outline
                            : Icons.open_in_new,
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
              if (release.sourceUrl.isScheme('https'))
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
