import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/library_store.dart';
import 'device.dart';
import 'library_state.dart';
import 'release_actions.dart';
import 'theme.dart';
import 'tiles.dart';

/// Обране та історія перегляду.
class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider).value ?? const LibraryState();
    final history = library.titles;
    final favorites = library.favoriteTitles;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge,
        title: const Text('Моє'),
      ),
      body: favorites.isEmpty && history.isEmpty
          ? const _Empty()
          : CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              slivers: [
                if (history.isNotEmpty)
                  SliverToBoxAdapter(child: _History(entries: history)),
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Очистити історію?'),
        content: const Text('Місця, де зупинився перегляд, теж зникнуть.'),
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
