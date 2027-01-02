import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../sources/catalog.dart';
import '../../sources/tmdb.dart' show CatalogRequest;
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/kind_chips.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../providers.dart';
import 'sort_chip.dart';

/// Добірка фільмів або серіалів із TMDB, наприклад одного жанру.
class CatalogPage extends ConsumerStatefulWidget {
  const CatalogPage({
    super.key,
    required this.title,
    required this.queries,
    required this.kind,
  });

  final String title;

  /// Запит для кожного типу, який має таку добірку.
  final Map<TitleKind, CatalogQuery> queries;

  /// Тип, показаний спершу.
  final TitleKind kind;

  @override
  ConsumerState<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends ConsumerState<CatalogPage> {
  late TitleKind _kind = widget.kind;
  late SortOrder _sort = widget.queries[widget.kind]!.sort;

  @override
  Widget build(BuildContext context) {
    final tv = ref.watch(isTvProvider);
    final metrics = TileMetrics.of(context, tv: tv);
    return Scaffold(
      appBar: AppBar(),
      body: CustomScrollView(
        key: ValueKey((_kind, _sort)),
        scrollCacheExtent: CatalogGrid.cacheExtent(tv: tv),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: metrics.edge),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (widget.queries.length > 1)
                          KindChips(
                            all: false,
                            selected: _kind,
                            onSelected: (kind) => setState(() => _kind = kind!),
                          ),
                        if (!widget.queries[_kind]!.trending)
                          SortChip(
                            options: [
                              for (final order in SortOrder.values)
                                if (order.inCatalog) order,
                            ],
                            selected: _sort,
                            onSelected: (sort) => setState(() => _sort = sort),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          CatalogGrid(
            query: widget.queries[_kind]!.sortedBy(_sort),
            autofocus: tv,
          ),
        ],
      ),
    );
  }
}

/// Підпис плитки, коли за цією оцінкою впорядковано.
String? imdbNote(double? score) =>
    score == null ? null : 'IMDb ${score.toStringAsFixed(1)}';

/// Сітка добірки, яка сама довантажує наступні сторінки.
class CatalogGrid extends ConsumerWidget {
  const CatalogGrid({super.key, required this.query, this.autofocus = false});

  final CatalogQuery query;

  /// Перша плитка отримує фокус пульта.
  final bool autofocus;

  /// Кожна плитка поза екраном — зайвий запит до трекера.
  /// Пульту потрібен один ряд наперед.
  static ScrollCacheExtent cacheExtent({required bool tv}) =>
      ScrollCacheExtent.pixels(tv ? 200 : 0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = catalogProvider(query);
    final found = ref.watch(provider);
    final list = found.value;
    if (list == null || list.titles.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: found.isLoading
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    const CircularProgressIndicator(),
                    if (query.sort == SortOrder.imdb)
                      const Text('Порівнюємо оцінки IMDb…'),
                  ],
                )
              : found.hasError
              ? _Failure(onRetry: () => ref.invalidate(provider))
              : const Text('Нічого не знайдено'),
        ),
      );
    }
    final titles = list.titles;
    return SliverMainAxisGroup(
      slivers: [
        PosterGrid(
          itemCount: titles.length,
          itemBuilder: (_, index) => CatalogTile(
            key: ValueKey((titles[index].kind, titles[index].id)),
            title: titles[index],
            heroPrefix: 'catalog',
            note: imdbNote(list.imdb[CatalogRequest(titles[index])]),
            autofocus: autofocus && index == 0,
          ),
        ),
        if (list.hasMore)
          LoadMoreRow(
            page: titles.length,
            failed: list.failed,
            onLoad: ref.read(provider.notifier).loadMore,
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }
}

/// Кінець списку: догорнули — вантажиться наступна сторінка.
class LoadMoreRow extends StatelessWidget {
  const LoadMoreRow({
    super.key,
    required this.page,
    required this.failed,
    required this.onLoad,
  });

  /// Змінюється з кожною завантаженою сторінкою, щоб рядок спрацював знову.
  final Object page;
  final bool failed;
  final VoidCallback onLoad;

  @override
  Widget build(BuildContext context) =>
      // Навіть лінивий список одразу будує перший рядок, хоч би як далеко він
      // був, і сторінки вантажилися б одна за одною без прокручування.
      SliverLayoutBuilder(
        builder: (_, constraints) => SliverToBoxAdapter(
          child: constraints.remainingCacheExtent <= 0
              ? const SizedBox(height: 84)
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: failed
                        ? _Failure(onRetry: onLoad)
                        : _More(key: ValueKey(page), onShown: onLoad),
                  ),
                ),
        ),
      );
}

class _More extends StatefulWidget {
  const _More({super.key, required this.onShown});

  final VoidCallback onShown;

  @override
  State<_More> createState() => _MoreState();
}

class _MoreState extends State<_More> {
  @override
  void initState() {
    super.initState();
    // Під час побудови стан змінювати не можна.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onShown();
    });
  }

  @override
  Widget build(BuildContext context) => const CircularProgressIndicator();
}

class _Failure extends StatelessWidget {
  const _Failure({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 12,
    children: [
      const Text('Не вдалося завантажити фільми'),
      FilledButton(onPressed: onRetry, child: const Text('Спробувати ще')),
    ],
  );
}
