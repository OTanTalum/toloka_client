import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../storage/library_store.dart';
import 'desktop.dart';
import 'device.dart';
import 'formatting.dart';
import 'motion.dart';
import 'poster_image.dart';
import 'theme.dart';

/// Натискна область плитки. Під фокусом пульта чи клавіатури збільшується
/// й отримує рамку.
class FocusableTile extends StatefulWidget {
  const FocusableTile({
    super.key,
    required this.label,
    required this.onTap,
    required this.builder,
    this.scale = 1.06,
    this.autofocus = false,
  });

  /// Повний опис для зчитувача екрана.
  final String label;

  /// null — плитка лише для перегляду, але пульт може на ній стати.
  final VoidCallback? onTap;
  final bool autofocus;
  final Widget Function(BuildContext context, bool focused) builder;
  final double scale;

  @override
  State<FocusableTile> createState() => _FocusableTileState();
}

class _FocusableTileState extends State<FocusableTile> {
  bool _focused = false;
  bool _pressed = false;
  bool _hovered = false;

  void _press(bool pressed) {
    if (widget.onTap != null) setState(() => _pressed = pressed);
  }

  void _highlight(bool focused) {
    setState(() => _focused = focused);
    if (!focused) return;
    // Плитка під фокусом стоїть посередині, тож видно і підпис, і сусідні.
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: motion(context, 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: widget.onTap != null,
    label: widget.label,
    excludeSemantics: true,
    onTap: widget.onTap,
    child: FocusableActionDetector(
      autofocus: widget.autofocus,
      mouseCursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      onShowFocusHighlight: _highlight,
      onShowHoverHighlight: (hovered) => setState(() => _hovered = hovered),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onTap?.call(),
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        child: AnimatedScale(
          scale: _pressed
              ? 0.95
              : _focused
              ? widget.scale
              : _hovered && widget.onTap != null
              ? 1.03
              : 1,
          duration: motion(context, 180),
          curve: Curves.easeOutCubic,
          child: widget.builder(context, _focused),
        ),
      ),
    ),
  );
}

/// Зображення плитки зі скругленням і рамкою фокуса.
class TileFrame extends StatelessWidget {
  const TileFrame({super.key, required this.focused, required this.child});

  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      borderRadius: tileRadius,
      border: focused
          ? Border.all(color: AppColors.focus, width: 4)
          : Border.all(color: const Color(0x14FFFFFF)),
    ),
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      // Темна лінія відділяє рамку від світлого постера.
      decoration: BoxDecoration(
        borderRadius: tileRadius,
        border: focused
            ? Border.all(color: AppColors.background, width: 6)
            : null,
      ),
      child: ClipRRect(borderRadius: tileRadius, child: child),
    ),
  );
}

class TileBadge extends StatelessWidget {
  const TileBadge(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xCC0B0D12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Text(
        text,
        textScaler: TextScaler.noScaling,
        style: const TextStyle(
          color: AppColors.text,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

/// Великий постер із назвою. Займає ширину, яку дав батьківський віджет.
class PosterTile extends ConsumerWidget {
  const PosterTile({
    super.key,
    required this.group,
    required this.heroTag,
    required this.onTap,
    this.note,
    this.autofocus = false,
  });

  final TitleGroup group;
  final bool autofocus;

  /// Напис унизу постера, наприклад назва трекера.
  final String? note;
  final Object heroTag;
  final VoidCallback onTap;

  static double height(
    BuildContext context,
    double width, {
    required bool tv,
  }) => width * 1.5 + TileMetrics.captionHeight(context, tv: tv);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final style = Theme.of(context).textTheme.titleSmall;
    return FocusableTile(
      autofocus: autofocus,
      label: [describeGroup(group), ?note].join(', '),
      onTap: onTap,
      builder: (context, focused) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: TileFrame(
              focused: focused,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ImageHero(
                    tag: heroTag,
                    child: PosterImage(group: group),
                  ),
                  Positioned(left: 8, top: 8, child: GroupBadges(group: group)),
                  if (note case final note?)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: TileBadge(note),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            group.name,
            maxLines: tv ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          // Рік відрізняє ремейки з тією самою назвою.
          Text(
            tv && focused ? groupMeta(group) : _yearAndSeasons(group),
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

/// Найкраща якість і українська доріжка серед роздач.
class GroupBadges extends StatelessWidget {
  const GroupBadges({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 4,
    children: [
      if (group.quality case final quality?) TileBadge(quality.label),
      if (group.ukrainian case final ukrainian?) TileBadge(ukrainian.badge),
    ],
  );
}

/// Плитка 16:9 «Продовжити перегляд» із прогресом.
class WideTile extends StatelessWidget {
  const WideTile({super.key, required this.entry, required this.onTap});

  final WatchEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final group = entry.group;
    final text = Theme.of(context).textTheme;
    // Великий системний шрифт лишає місце лише для одного рядка назви.
    final lines = MediaQuery.textScalerOf(context).scale(1) > 1.2 ? 1 : 2;
    final left = '${formatDuration(entry.duration - entry.position)} до кінця';
    return FocusableTile(
      label: 'Продовжити: ${group.name}, $left',
      onTap: onTap,
      builder: (context, focused) => AspectRatio(
        aspectRatio: 16 / 9,
        child: TileFrame(
          focused: focused,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PosterBackdrop(group: group),
              Row(
                children: [
                  AspectRatio(
                    aspectRatio: 2 / 3,
                    child: PosterImage(group: group),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 4,
                        children: [
                          const Icon(
                            Icons.play_circle_fill,
                            color: AppColors.accent,
                            size: 32,
                          ),
                          Flexible(
                            child: Text(
                              group.name,
                              maxLines: lines,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleSmall,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              left,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: LinearProgressIndicator(
                  value: entry.progress,
                  minHeight: 4,
                  backgroundColor: const Color(0x55FFFFFF),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Збільшена під фокусом плитка виходить за межі ряду вгору та вниз,
/// але прокручені плитки не мають накладатися на сусідів збоку.
class _RailClipper extends CustomClipper<Rect> {
  const _RailClipper();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    0,
    -TileMetrics.gap,
    size.width,
    size.height + TileMetrics.gap,
  );

  @override
  bool shouldReclip(_RailClipper oldClipper) => false;
}

/// Горизонтальний ряд плиток із заголовком, на всю ширину екрана:
/// відступ від краю він додає сам.
class TileRail extends ConsumerWidget {
  const TileRail({
    super.key,
    required this.title,
    required this.itemCount,
    required this.itemWidth,
    required this.itemHeight,
    required this.itemBuilder,
    this.cacheExtent,
    this.onMore,
  });

  final String title;
  final int itemCount;
  final double itemWidth;
  final double itemHeight;
  final IndexedWidgetBuilder itemBuilder;

  /// Скільки готувати за краєм екрана; null — типово.
  final ScrollCacheExtent? cacheExtent;

  /// Відкриває весь список. null — у ряді вже все.
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    final heading = Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Пульт і клавіатура ходять самими плитками, для них «Більше» в кінці.
        if (onMore != null && !tv)
          Padding(
            // Кнопка вища за текст, а відстань між рядами має бути та сама.
            padding: EdgeInsets.fromLTRB(metrics.edge, 14, metrics.edge - 8, 2),
            child: Row(
              children: [
                Expanded(child: heading),
                ExcludeFocus(
                  child: TextButton.icon(
                    onPressed: onMore,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.chevron_right, size: 20),
                    label: Text('Більше', semanticsLabel: 'Більше: $title'),
                  ),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: EdgeInsets.fromLTRB(metrics.edge, 24, metrics.edge, 12),
            child: heading,
          ),
        SizedBox(
          height: itemHeight,
          child: ClipRect(
            clipper: const _RailClipper(),
            child: Cascade(
              // Слабкій приставці вистачає роботи із зображеннями.
              enabled: !tv,
              builder: (_, item) => RailArrows(
                enabled: ref.watch(isDesktopProvider),
                builder: (controller) => ListView.separated(
                  controller: controller,
                  scrollDirection: Axis.horizontal,
                  scrollCacheExtent: cacheExtent,
                  clipBehavior: Clip.none,
                  padding: EdgeInsets.symmetric(horizontal: metrics.edge),
                  itemCount: itemCount + (onMore == null ? 0 : 1),
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: TileMetrics.gap),
                  itemBuilder: (context, index) => SizedBox(
                    width: itemWidth,
                    child: item(
                      index,
                      index == itemCount
                          ? _MoreTile(title: title, onTap: onMore!)
                          : itemBuilder(context, index),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Остання плитка ряду, веде до всього списку.
class _MoreTile extends StatelessWidget {
  const _MoreTile({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FocusableTile(
    label: 'Більше: $title',
    onTap: onTap,
    builder: (context, focused) => Align(
      alignment: Alignment.topCenter,
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: TileFrame(
          focused: focused,
          child: ColoredBox(
            color: AppColors.surface,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                const Icon(
                  Icons.arrow_forward,
                  size: 32,
                  color: AppColors.accent,
                ),
                Text('Більше', style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Контури плиток, поки дані вантажаться.
class RailSkeleton extends ConsumerWidget {
  const RailSkeleton({super.key, required this.title, this.animated = true});

  final String title;

  /// Ряд далеко від екрана лише займає місце, без зайвих кадрів.
  final bool animated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final width = TileMetrics.of(context, tv: tv).poster;
    return ExcludeFocus(
      child: TileRail(
        title: title,
        itemCount: 6,
        itemWidth: width,
        itemHeight: PosterTile.height(context, width, tv: tv),
        itemBuilder: (_, _) => animated
            ? const Align(
                alignment: Alignment.topCenter,
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: Shimmer(
                    color: AppColors.surface,
                    highlight: AppColors.surfaceHigh,
                  ),
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

/// Сітка великих постерів на всю ширину.
class PosterSliverGrid extends ConsumerWidget {
  const PosterSliverGrid({
    super.key,
    required this.groups,
    required this.heroPrefix,
    required this.onTap,
  });

  final List<TitleGroup> groups;
  final String heroPrefix;
  final void Function(TitleGroup group, Object heroTag) onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PosterGrid(
    itemCount: groups.length,
    itemBuilder: (_, index) {
      final group = groups[index];
      final tag = '$heroPrefix/${group.key}';
      return PosterTile(
        group: group,
        heroTag: tag,
        onTap: () => onTap(group, tag),
      );
    },
  );
}

/// Сітка плиток розміру постера з підписом.
class PosterGrid extends ConsumerWidget {
  const PosterGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: metrics.edge, vertical: 12),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          const gap = TileMetrics.gap;
          final width = constraints.crossAxisExtent;
          final columns = ((width + gap) / (metrics.poster + gap))
              .round()
              .clamp(2, 8);
          final tile = (width - gap * (columns - 1)) / columns;
          return Cascade(
            enabled: !tv,
            builder: (_, item) => SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: gap,
                mainAxisSpacing: 16,
                mainAxisExtent: PosterTile.height(context, tile, tv: tv),
              ),
              itemCount: itemCount,
              itemBuilder: (context, index) =>
                  item(index, itemBuilder(context, index)),
            ),
          );
        },
      ),
    );
  }
}

String _yearAndSeasons(TitleGroup group) => [
  if (group.year case final year?) '$year',
  if (group.seasons case final seasons?)
    formatSeasons(seasons)
  else if (group.kind == TitleKind.series)
    group.kind.label,
].join(' · ');

String groupMeta(TitleGroup group) => [
  if (_yearAndSeasons(group) case final text when text.isNotEmpty) text,
  ?group.quality?.label,
  ?group.ukrainian?.label,
].join(' · ');

String describeGroup(TitleGroup group) =>
    [group.name, groupMeta(group)].where((s) => s.isNotEmpty).join(', ');
