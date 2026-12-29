import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../storage/library_store.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/film_strip.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../title/release_actions.dart';
import '../together/join_room.dart';
import 'library_state.dart';
import 'open_torrent.dart';
import 'shared_history.dart';
import 'waiting_state.dart';

/// Очікуване, історія перегляду та обране.
class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider).value ?? const LibraryState();
    final history = library.titles;
    final favorites = library.favoriteTitles;
    final waiting = ref.watch(waitingProvider).value ?? const WaitingState();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge,
        title: const Text('Моє'),
      ),
      body: favorites.isEmpty && history.isEmpty && waiting.entries.isEmpty
          ? const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Actions(),
                Expanded(child: _Empty()),
              ],
            )
          : CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              slivers: [
                const SliverToBoxAdapter(child: _Actions()),
                for (final entry in waiting.arrived)
                  SliverToBoxAdapter(child: _Arrived(entry: entry)),
                if (history.isNotEmpty)
                  SliverToBoxAdapter(child: _History(entries: history)),
                if (waiting.pending.isNotEmpty) ...[
                  const SliverToBoxAdapter(child: _Header('Чекаю')),
                  PosterGrid(
                    itemCount: waiting.pending.length,
                    itemBuilder: (_, index) {
                      final title = waiting.pending[index].title;
                      return CatalogTile(
                        key: ValueKey((title.kind, title.id)),
                        title: title,
                        heroPrefix: 'waiting',
                      );
                    },
                  ),
                ],
                if (favorites.isNotEmpty) ...[
                  const SliverToBoxAdapter(child: _Header('Обране')),
                  PosterSliverGrid(
                    groups: favorites,
                    heroPrefix: 'favorites',
                    onTap: (group, tag) => ref.openTitle(group, heroTag: tag),
                  ),
                ],
              ],
            ),
    );
  }
}

/// Очікуваний фільм, який з'явився на трекерах.
class _Arrived extends ConsumerWidget {
  const _Arrived({required this.entry});

  final WaitingEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edge = TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge;
    final text = Theme.of(context).textTheme;
    final group = entry.group!;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: tileRadius,
          border: Border.all(color: AppColors.accent),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            spacing: 14,
            children: [
              ClipRRect(
                borderRadius: tileRadius,
                child: SizedBox(
                  width: 74,
                  height: 111,
                  child: CatalogPoster(title: entry.title, cacheWidth: 240),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    const Text(
                      'З’явилося на трекерах',
                      style: TextStyle(
                        color: AppColors.accent,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                    Text(entry.title.title, style: text.titleMedium),
                    Text(
                      [
                        ?group.quality?.label,
                        ?group.ukrainian?.label,
                      ].join(' · '),
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: () => ref.openArrived(entry),
                          child: const Text('Відкрити'),
                        ),
                        TextButton(
                          onPressed: () => ref
                              .read(waitingProvider.notifier)
                              .remove(entry.title),
                          child: const Text('Прибрати'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Actions extends ConsumerWidget {
  const _Actions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edge = TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
      child: const Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [OpenTorrentButton(), JoinRoomButtons()],
      ),
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.entries});

  final List<WatchEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = TileMetrics.of(context, tv: ref.watch(isTvProvider));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TileRail(
          title: 'Історія',
          itemCount: entries.length,
          itemWidth: metrics.wide,
          itemHeight: metrics.wide * 9 / 16,
          itemBuilder: (_, index) => WideTile(
            entry: entries[index],
            onTap: () => ref.resume(entries[index]),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: metrics.edge - 12),
          child: TextButton.icon(
            onPressed: () => _confirmClear(context, ref),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Очистити історію'),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final shared = ref.read(sharedHistoryProvider).syncedAt != null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Очистити історію?'),
        content: Text(
          shared
              ? 'Місця, де зупинився перегляд, теж зникнуть. '
                    'Історія очиститься на всіх ваших пристроях.'
              : 'Місця, де зупинився перегляд, теж зникнуть.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Скасувати'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Очистити'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(libraryProvider.notifier).clearHistory();
    }
  }
}

class _Header extends ConsumerWidget {
  const _Header(this.title);

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edge = TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 24, edge, 0),
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Text(
        'Додайте фільм в обране або почніть перегляд, і він з’явиться тут.',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.textSecondary),
      ),
    ),
  );
}
