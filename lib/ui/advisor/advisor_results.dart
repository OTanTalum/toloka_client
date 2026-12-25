import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../advisor/similarity.dart';
import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/tmdb.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/film_strip.dart';
import '../common/kind_chips.dart';
import '../common/poster_image.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../common/wide_image.dart';
import '../providers.dart';
import '../title/release_actions.dart';
import 'advisor_page.dart';
import 'advisor_sheets.dart';
import 'advisor_state.dart';

/// Схоже на вибране: найсхожіше на банері, далі фільми й серіали окремо,
/// за спаданням схожості.
class AdvisorResults extends ConsumerWidget {
  const AdvisorResults({super.key, required this.entry});

  /// Ширина, за якої поруч зі списком вміщується вибір.
  static const _sideWidth = 1000.0;

  /// Скільки рядків кожного типу видно, поки показано обидва.
  static const _preview = 6;

  /// Фокус головної кнопки.
  final FocusNode entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(advisorProvider);
    final ranking = state.ranking ?? const <FilmMatch>[];
    final tv = ref.watch(isTvProvider);
    final edge = TileMetrics.of(context, tv: tv).edge;
    if (ranking.isEmpty) return _Nothing(entry: entry);
    final kinds = {for (final match in ranking) match.film.title.kind};
    // Телевізор показує обидва ряди, перемикач там зайвий.
    final selected = tv || !kinds.contains(state.kind) ? null : state.kind;
    final best = selected == null
        ? ranking.first
        : ranking.firstWhere((m) => m.film.title.kind == selected);
    List<FilmMatch> rest(TitleKind kind) => [
      for (final match in ranking)
        if (match != best && match.film.title.kind == kind) match,
    ];
    final select = ref.read(advisorProvider.notifier).setKind;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = !tv && constraints.maxWidth >= _sideWidth;
        final columns = constraints.maxWidth >= TileMetrics.tabletWidth ? 2 : 1;
        Widget rows(List<FilmMatch> matches) => SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 28,
            mainAxisSpacing: 16,
            mainAxisExtent: _MatchRow.height(context),
          ),
          itemCount: matches.length,
          itemBuilder: (_, index) {
            final title = matches[index].film.title;
            return _MatchRow(
              key: ValueKey((title.kind, title.id)),
              match: matches[index],
              preferences: state.preferences,
            );
          },
        );
        final list = SliverMainAxisGroup(
          slivers: [
            if (kinds.length > 1)
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 12),
                sliver: SliverToBoxAdapter(
                  child: KindChips(selected: selected, onSelected: select),
                ),
              ),
            if (selected != null)
              rows(rest(selected))
            else
              for (final kind in TitleKind.values)
                if (rest(kind) case final matches when matches.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _Heading(
                      kind: kind,
                      onAll: kinds.length > 1 && matches.length > _preview
                          ? () => select(kind)
                          : null,
                    ),
                  ),
                  rows(
                    kinds.length > 1
                        ? matches.take(_preview).toList()
                        : matches,
                  ),
                ],
          ],
        );
        return CustomScrollView(
          // Кожен рядок поза екраном — зайвий запит до трекера.
          // Пульту потрібен один ряд наперед.
          scrollCacheExtent: ScrollCacheExtent.pixels(tv ? 200 : 0),
          slivers: [
            SliverToBoxAdapter(
              child: _Banner(
                entry: entry,
                match: best,
                preferences: state.preferences,
              ),
            ),
            if (!side)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(edge, 8, edge, 12),
                sliver: SliverToBoxAdapter(child: _Toolbar(picks: state.picks)),
              ),
            if (tv)
              for (final kind in TitleKind.values)
                if (rest(kind) case final matches when matches.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _TvRail(
                      title: kind.plural,
                      matches: matches,
                      preferences: state.preferences,
                    ),
                  )
                else
                  const SliverToBoxAdapter()
            else if (side)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
                sliver: SliverCrossAxisGroup(
                  slivers: [
                    SliverCrossAxisExpanded(flex: 1, sliver: list),
                    SliverConstrainedCrossAxis(
                      maxExtent: 332,
                      sliver: SliverPadding(
                        padding: const EdgeInsets.only(left: 32),
                        sliver: SliverToBoxAdapter(child: _Side(state: state)),
                      ),
                    ),
                  ],
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: edge),
                sliver: list,
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({required this.kind, this.onAll});

  final TitleKind kind;

  /// null — усе вже на екрані.
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              kind.plural,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        if (onAll != null)
          TextButton(onPressed: onAll, child: const Text('Показати всі')),
      ],
    ),
  );
}

class _Nothing extends ConsumerWidget {
  const _Nothing({required this.entry});

  final FocusNode entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 16,
      children: [
        const Text('Нічого схожого не знайдено'),
        FilledButton(
          focusNode: entry,
          onPressed: ref.read(advisorProvider.notifier).back,
          child: const Text('Змінити вибір'),
        ),
      ],
    ),
  );
}

final _quiet = FilledButton.styleFrom(
  backgroundColor: AppColors.surfaceHigh,
  foregroundColor: AppColors.text,
  padding: const EdgeInsets.symmetric(horizontal: 16),
);

class _Toolbar extends ConsumerWidget {
  const _Toolbar({required this.picks});

  final List<TmdbTitle> picks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final thumbnails = _Picks(picks: picks, width: 28);
    return Wrap(
      alignment: tv ? WrapAlignment.start : WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        if (!tv) thumbnails,
        const _Actions(),
        // Кнопки стоять під кнопками банера, інакше пульт їх минає.
        if (tv) thumbnails,
      ],
    );
  }
}

class _Actions extends ConsumerWidget {
  const _Actions();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      FilledButton.icon(
        style: _quiet,
        onPressed: ref.read(advisorProvider.notifier).back,
        icon: const Icon(Icons.edit, size: 18),
        label: const Text('Змінити'),
      ),
      FilledButton.icon(
        style: _quiet,
        onPressed: () => showPreferences(context),
        icon: const Icon(Icons.tune, size: 18),
        label: const Text('Важливе'),
      ),
    ],
  );
}

class _Picks extends StatelessWidget {
  const _Picks({required this.picks, required this.width});

  final List<TmdbTitle> picks;
  final double width;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      for (final title in picks)
        Semantics(
          label: title.title,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              width: width,
              height: width * 1.5,
              child: CatalogPoster(title: title, cacheWidth: 160),
            ),
          ),
        ),
    ],
  );
}

/// Вибір і смак поруч зі списком на широкому екрані.
class _Side extends StatelessWidget {
  const _Side({required this.state});

  final AdvisorState state;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 16,
    children: [
      Text('Ваш вибір', style: Theme.of(context).textTheme.titleLarge),
      _Picks(picks: state.picks, width: 52),
      const _Actions(),
      if (state.step case final step?) TasteChips(profile: step.profile),
    ],
  );
}

class _Banner extends ConsumerWidget {
  const _Banner({
    required this.entry,
    required this.match,
    required this.preferences,
  });

  final FocusNode entry;
  final FilmMatch match;
  final Preferences preferences;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final edge = TileMetrics.of(context, tv: tv).edge;
    final size = MediaQuery.sizeOf(context);
    final title = match.film.title;
    final text = Theme.of(context).textTheme;
    final group = ref.watch(availabilityProvider(CatalogRequest(title))).value;
    final tag = 'advisor/${title.kind.name}/${title.id}';
    final reason = matchReasons(match).firstOrNull;
    return Stack(
      children: [
        Positioned.fill(
          child: switch (title.artwork.wide ?? title.artwork.poster) {
            null => TitleColor(name: title.title),
            final url => RemoteImage(
              url: url,
              cacheWidth: wideImageWidth,
              placeholder: TitleColor(name: title.title),
            ),
          },
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.4, 1],
                colors: [
                  Color(0x4D0B0D12),
                  Color(0x800B0D12),
                  AppColors.background,
                ],
              ),
            ),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (size.height * (tv ? 0.42 : 0.4)).clamp(200, 380),
            minWidth: double.infinity,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              edge,
              MediaQuery.paddingOf(context).top + 24,
              edge,
              8,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 10,
                  children: [
                    Text(
                      formatScore(match.score(preferences)),
                      style: text.headlineMedium?.copyWith(
                        fontSize: 42,
                        height: 1,
                        color: AppColors.accent,
                      ),
                    ),
                    const Text(
                      'найсхожіше',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  title.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.headlineMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    kindAndYear(title),
                    ?group?.quality?.label,
                    ?reason,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    if (group != null)
                      FilledButton.icon(
                        onPressed: () => ref.openTitle(group, heroTag: tag),
                        icon: const Icon(Icons.info_outline),
                        label: const Text('Докладніше'),
                      ),
                    FilledButton(
                      // Наявність торенту з'ясовується згодом, а фокус
                      // пульта потрібен одразу.
                      focusNode: entry,
                      style: _quiet,
                      onPressed: () => showMatch(context, match),
                      child: const Text('Чому саме він'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Перевірено, і торенту немає.
bool isMissing(AsyncValue<TitleGroup?> availability) =>
    !availability.isLoading &&
    availability.hasValue &&
    availability.value == null;

String availabilityText(AsyncValue<TitleGroup?> availability) =>
    availability.isLoading
    ? 'перевіряємо…'
    : availability.hasError
    ? 'не перевірено'
    : switch (availability.value) {
        null => 'немає торенту',
        final group => group.quality?.label ?? 'є торент',
      };

class _MatchRow extends ConsumerWidget {
  const _MatchRow({super.key, required this.match, required this.preferences});

  static const _poster = 76.0;

  final FilmMatch match;
  final Preferences preferences;

  /// Назва у два рядки, рік і дві причини з урахуванням розміру шрифту.
  static double height(BuildContext context) {
    final text = MediaQuery.textScalerOf(context).scale(1) * 104;
    return text > _poster * 1.5 ? text : _poster * 1.5;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = match.film.title;
    final availability = ref.watch(availabilityProvider(CatalogRequest(title)));
    final missing = isMissing(availability);
    final group = availability.value;
    final tag = 'advisor/${title.kind.name}/${title.id}';
    final reasons = matchReasons(match).take(2).toList();
    final score = formatScore(match.score(preferences));
    final status = availabilityText(availability);
    final details = [
      if (title.year case final year?) '$year',
      status,
    ].join(' · ');
    return Row(
      children: [
        Expanded(
          child: FocusableTile(
            scale: 1.02,
            label: [
              title.title,
              details,
              'схожість $score',
              ...reasons,
            ].join(', '),
            // Без торенту дивитися нічого, але можна дізнатися, чим схожий.
            onTap: () => group == null
                ? showMatch(context, match)
                : ref.openTitle(group, heroTag: tag),
            builder: (_, focused) => Row(
              spacing: 14,
              children: [
                SizedBox(
                  width: _poster,
                  height: _poster * 1.5,
                  child: TileFrame(
                    focused: focused,
                    child: missing
                        ? LockedImage(
                            iconSize: 20,
                            child: CatalogPoster(title: title),
                          )
                        : CatalogPoster(title: title),
                  ),
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        title.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: missing
                              ? AppColors.textSecondary
                              : AppColors.text,
                        ),
                      ),
                      for (final (index, line) in [details, ...reasons].indexed)
                        Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: index == 1
                                ? AppColors.text
                                : AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Tooltip(
          message: 'Чому схожий',
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: missing ? AppColors.text : AppColors.accent,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: const TextStyle(
                fontFamily: 'Manrope',
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            onPressed: () => showMatch(context, match),
            child: Text(score),
          ),
        ),
      ],
    );
  }
}

class _TvRail extends ConsumerWidget {
  const _TvRail({
    required this.title,
    required this.matches,
    required this.preferences,
  });

  static const _width = 132.0;

  final String title;
  final List<FilmMatch> matches;
  final Preferences preferences;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TileRail(
    title: title,
    itemCount: matches.length,
    itemWidth: _width,
    itemHeight: PosterTile.height(context, _width, tv: true),
    itemBuilder: (_, index) => _TvTile(
      key: ValueKey((
        matches[index].film.title.kind,
        matches[index].film.title.id,
      )),
      match: matches[index],
      preferences: preferences,
    ),
  );
}

class _TvTile extends ConsumerWidget {
  const _TvTile({super.key, required this.match, required this.preferences});

  final FilmMatch match;
  final Preferences preferences;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = match.film.title;
    final availability = ref.watch(availabilityProvider(CatalogRequest(title)));
    final score = formatScore(match.score(preferences));
    final style = Theme.of(context).textTheme.titleSmall;
    final status = availabilityText(availability);
    return FocusableTile(
      label: [title.title, status, 'схожість $score'].join(', '),
      // На телевізорі причини й перехід до фільму — в одному вікні.
      onTap: () => showMatch(context, match),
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
                  if (isMissing(availability))
                    LockedImage(child: CatalogPoster(title: title))
                  else
                    CatalogPoster(title: title),
                  Positioned(left: 8, top: 8, child: TileBadge(score)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          Text(
            [if (title.year case final year?) '$year', status].join(' · '),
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
