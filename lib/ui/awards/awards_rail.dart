import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../sources/awards.dart';
import '../common/device.dart';
import '../common/motion.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../providers.dart';
import 'awards_page.dart';

/// Ряд премій і фестивалів на головній. Запити йдуть лише після відкриття.
class AwardsRail extends ConsumerWidget {
  const AwardsRail({super.key, required this.kind});

  /// null — і фільми, і серіали.
  final TitleKind? kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Без каталогу немає ні назв, ні постерів учасників.
    if (ref.watch(tmdbProvider) == null) return const SizedBox.shrink();
    final events = [
      for (final event in AwardEvent.values)
        if (kind == null || event.kind == null || event.kind == kind) event,
    ];
    final width = TileMetrics.of(context, tv: ref.watch(isTvProvider)).wide;
    return TileRail(
      title: 'Кінонагороди',
      itemCount: events.length,
      itemWidth: width,
      itemHeight: width * 9 / 16,
      itemBuilder: (context, index) => _AwardTile(event: events[index]),
    );
  }
}

class _AwardTile extends StatelessWidget {
  const _AwardTile({required this.event});

  final AwardEvent event;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FocusableTile(
      label: '${event.label}, ${event.description}',
      onTap: () =>
          Navigator.of(context)
              .push<void>(fadeRoute(context, AwardsPage(event: event))),
      builder: (_, focused) => TileFrame(
        focused: focused,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF4A3510), AppColors.surface],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.emoji_events_outlined,
                  color: AppColors.accent,
                  size: 32,
                ),
                const Spacer(),
                Text(
                  event.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleLarge,
                ),
                Flexible(
                  flex: 2,
                  child: Text(
                    event.description,
                    maxLines: 2,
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
      ),
    );
  }
}
