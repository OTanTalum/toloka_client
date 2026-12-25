import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../advisor/similarity.dart';
import '../sources/release_source.dart';
import '../sources/tmdb.dart';
import 'advisor_results.dart';
import 'advisor_state.dart';
import 'device.dart';
import 'film_strip.dart';
import 'formatting.dart';
import 'home_page.dart';
import 'motion.dart';
import 'providers.dart';
import 'theme.dart';
import 'tiles.dart';

/// Радник: вибір до п'яти фільмів, підбір і список схожих.
class AdvisorPage extends ConsumerStatefulWidget {
  const AdvisorPage({super.key});

  @override
  ConsumerState<AdvisorPage> createState() => _AdvisorPageState();
}

enum _Stage { pick, analysis, results }

class _AdvisorPageState extends ConsumerState<AdvisorPage> {
  final _page = FocusNode(canRequestFocus: false, skipTraversal: true);

  /// Головна кнопка кожного етапу.
  final _entries = {for (final stage in _Stage.values) stage: FocusNode()};

  @override
  void dispose() {
    _page.dispose();
    for (final entry in _entries.values) {
      entry.dispose();
    }
    super.dispose();
  }

  /// Натиснута кнопка зникає разом з етапом. Без цього фокус пульта
  /// перескочив би в бічне меню.
  void _moveFocus(_Stage stage) {
    if (!ref.read(isTvProvider) || !_page.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _entries[stage]!.requestFocus(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = advisorProvider.select(
      (s) => s.running
          ? _Stage.analysis
          : s.ranking != null
          ? _Stage.results
          : _Stage.pick,
    );
    final stage = ref.watch(current);
    ref.listen(current, (_, next) => _moveFocus(next));
    final entry = _entries[stage]!;
    return Scaffold(
      body: Focus(
        focusNode: _page,
        child: AnimatedSwitcher(
          duration: motion(context, 300),
          child: ref.watch(tmdbProvider) == null
              ? const _NoCatalog()
              : switch (stage) {
                  _Stage.pick => _PickPage(entry: entry),
                  _Stage.analysis => _AnalysisPage(entry: entry),
                  _Stage.results => AdvisorResults(entry: entry),
                },
        ),
      ),
    );
  }
}

class _NoCatalog extends ConsumerWidget {
  const _NoCatalog();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        spacing: 16,
        children: [
          const Icon(Icons.theaters, size: 56, color: AppColors.textSecondary),
          Text(
            'Радник порівнює фільми за каталогом TMDB',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Додайте ключ TMDB у налаштуваннях, щоб він запрацював.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
          FilledButton(
            autofocus: ref.watch(isTvProvider),
            onPressed: () =>
                ref.read(homeTabProvider.notifier).open(HomeTab.settings),
            child: const Text('Відкрити налаштування'),
          ),
        ],
      ),
    ),
  );
}

class _PickPage extends ConsumerStatefulWidget {
  const _PickPage({required this.entry});

  final FocusNode entry;

  @override
  ConsumerState<_PickPage> createState() => _PickPageState();
}

class _PickPageState extends ConsumerState<_PickPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  /// Після підбору сторінка стоїть згори, де видно плівку й збій.
  final _scroll = ScrollController(keepScrollOffset: false);
  String _query = '';

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toggle(TmdbTitle title) {
    final state = ref.read(advisorProvider);
    if (state.isFull && !state.isPicked(title)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Уже вибрано 5 фільмів. Приберіть один із плівки.'),
          ),
        );
      return;
    }
    ref.read(advisorProvider.notifier).toggle(title);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(advisorProvider);
    ref.listen(advisorProvider.select((s) => s.failure), (_, failure) {
      if (failure != null && _scroll.hasClients) _scroll.jumpTo(0);
    });
    final tv = ref.watch(isTvProvider);
    final edge = TileMetrics.of(context, tv: tv).edge;
    final wide = MediaQuery.sizeOf(context).width >= TileMetrics.tabletWidth;
    final text = Theme.of(context).textTheme;
    final start = FilledButton.icon(
      focusNode: widget.entry,
      onPressed: state.picks.isEmpty
          ? null
          : ref.read(advisorProvider.notifier).start,
      icon: const Icon(Icons.theaters),
      label: Text(
        state.picks.isEmpty
            ? 'Підібрати схожі'
            : 'Підібрати схожі · ${state.picks.length}',
      ),
    );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text('Радник', style: text.headlineMedium),
        const Text(
          'Додайте до 5 фільмів, які вам до душі. Знайдемо схожі.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ],
    );
    final strip = FilmStrip(
      picks: state.picks,
      edge: wide ? 16 : edge,
      onRemove: ref.read(advisorProvider.notifier).toggle,
      onAdd: _focus.requestFocus,
    );
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              controller: _scroll,
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(edge, 16, edge, 16),
                  sliver: SliverToBoxAdapter(
                    child: wide
                        ? Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 24,
                            runSpacing: 12,
                            children: [heading, start],
                          )
                        : heading,
                  ),
                ),
                SliverToBoxAdapter(
                  child: wide
                      ? Padding(
                          padding: EdgeInsets.symmetric(horizontal: edge),
                          child: ClipRRect(
                            borderRadius: tileRadius,
                            child: strip,
                          ),
                        )
                      : strip,
                ),
                if (state.failure case final failure?)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        'Не вдалося підібрати: ${statusText(failure)}',
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(edge, 16, edge, 0),
                  sliver: SliverToBoxAdapter(child: _field()),
                ),
                if (_query.isNotEmpty)
                  ..._found(state, edge)
                else ...[
                  _rail('З вашого', ref.watch(ownFilmsProvider), state),
                  ..._popular(state, edge),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
          if (!wide)
            Padding(
              padding: EdgeInsets.fromLTRB(edge, 8, edge, 12),
              child: SizedBox(width: double.infinity, child: start),
            ),
        ],
      ),
    );
  }

  Widget _field() {
    void move(TraversalDirection direction) =>
        FocusManager.instance.primaryFocus?.focusInDirection(direction);
    return CallbackShortcuts(
      // Інакше поле вводу не відпускає фокус пульта.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            move(TraversalDirection.down),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            move(TraversalDirection.up),
      },
      child: TextField(
        controller: _text,
        focusNode: _focus,
        textInputAction: TextInputAction.search,
        onChanged: (value) => setState(() => _query = value.trim()),
        decoration: InputDecoration(
          hintText: 'Знайти фільм',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Очистити',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _text.clear();
                    setState(() => _query = '');
                  },
                ),
        ),
      ),
    );
  }

  Widget _rail(
    String title,
    AsyncValue<List<TmdbTitle>> films,
    AdvisorState state,
  ) {
    final found = films.value ?? const [];
    if (found.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final tv = ref.watch(isTvProvider);
    final width = TileMetrics.of(context, tv: tv).poster;
    return SliverToBoxAdapter(
      child: TileRail(
        title: title,
        itemCount: found.length,
        itemWidth: width,
        itemHeight: PosterTile.height(context, width, tv: tv),
        itemBuilder: (_, index) => _tile(found[index], state),
      ),
    );
  }

  List<Widget> _popular(AdvisorState state, double edge) {
    final films = ref.watch(popularFilmsProvider);
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(edge, 24, edge, 0),
        sliver: SliverToBoxAdapter(
          child: Text('Відомі', style: Theme.of(context).textTheme.titleLarge),
        ),
      ),
      _grid(
        films,
        state,
        empty: 'Каталог порожній',
        onRetry: () => ref.invalidate(popularFilmsProvider),
      ),
    ];
  }

  List<Widget> _found(AdvisorState state, double edge) => [
    _grid(
      ref.watch(advisorSearchProvider(_query)),
      state,
      empty: 'Нічого не знайдено',
      onRetry: () => ref.invalidate(advisorSearchProvider(_query)),
    ),
  ];

  Widget _grid(
    AsyncValue<List<TmdbTitle>> films,
    AdvisorState state, {
    required String empty,
    required VoidCallback onRetry,
  }) {
    final found = films.value ?? const [];
    if (found.isNotEmpty) {
      return PosterGrid(
        itemCount: found.length,
        itemBuilder: (_, index) => _tile(found[index], state),
      );
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.all(48),
        child: Center(
          child: films.isLoading
              ? const CircularProgressIndicator()
              : films.hasError
              ? Column(
                  spacing: 12,
                  children: [
                    Text(switch (films.error) {
                      SourceException(:final status) => statusText(status),
                      _ => 'Не вдалося завантажити',
                    }),
                    FilledButton(
                      onPressed: onRetry,
                      child: const Text('Спробувати ще'),
                    ),
                  ],
                )
              : Text(
                  empty,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
        ),
      ),
    );
  }

  Widget _tile(TmdbTitle title, AdvisorState state) => _PickTile(
    key: ValueKey(title.id),
    title: title,
    picked: state.isPicked(title),
    onTap: () => _toggle(title),
  );
}

class _PickTile extends ConsumerWidget {
  const _PickTile({
    super.key,
    required this.title,
    required this.picked,
    required this.onTap,
  });

  final TmdbTitle title;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = Theme.of(context).textTheme.titleSmall;
    return FocusableTile(
      label: [
        title.title,
        if (title.year case final year?) '$year',
        if (picked) 'вибрано',
      ].join(', '),
      onTap: onTap,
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
                  CatalogPoster(title: title),
                  if (picked) ...[
                    const ColoredBox(color: Color(0x800B0D12)),
                    const Center(
                      child: CircleAvatar(
                        radius: 24,
                        backgroundColor: AppColors.accent,
                        foregroundColor: AppColors.background,
                        child: Icon(Icons.check, size: 28),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title.title,
            maxLines: ref.watch(isTvProvider) ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          if (title.year case final year?)
            Text(
              '$year',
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

/// Поки триває підбір, видно, що спільного у вибраних фільмах.
class _AnalysisPage extends ConsumerWidget {
  const _AnalysisPage({required this.entry});

  final FocusNode entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(advisorProvider);
    final step = state.step;
    final tv = ref.watch(isTvProvider);
    final edge = TileMetrics.of(context, tv: tv).edge;
    final compared = step?.compared ?? 0;
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ListView(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(edge, 16, edge, 16),
                  child: Text(
                    'Читаємо ваш смак',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                FilmStrip(picks: state.picks, edge: edge),
                Padding(
                  padding: EdgeInsets.fromLTRB(edge, 20, edge, 16),
                  child: AnimatedSwitcher(
                    duration: motion(context, 400),
                    child: step == null
                        ? const SizedBox(width: double.infinity)
                        : TasteChips(profile: step.profile),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(edge, 8, edge, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  compared == 0
                      ? 'Шукаємо кандидатів'
                      : 'Порівнюємо фільми: $compared із ${step!.total}',
                ),
                LinearProgressIndicator(
                  value: compared == 0 ? null : compared / step!.total,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  backgroundColor: AppColors.surfaceHigh,
                ),
                FilledButton(
                  focusNode: entry,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.surfaceHigh,
                    foregroundColor: AppColors.text,
                  ),
                  onPressed: ref.read(advisorProvider.notifier).back,
                  child: const Text('Скасувати'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Спільні риси вибраних фільмів.
class TasteChips extends StatelessWidget {
  const TasteChips({super.key, required this.profile});

  final TasteProfile profile;

  @override
  Widget build(BuildContext context) {
    final years = profile.years;
    final rows = [
      ('Жанри', profile.genres.take(4)),
      ('Ключові слова', profile.keywords.take(5)),
      ('Режисери', profile.directors.take(3)),
      ('Настрій', profile.moods.take(4)),
      (
        'Роки',
        [
          if (years != null)
            years.$1 == years.$2 ? '${years.$1}' : '${years.$1}–${years.$2}',
        ],
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, values) in rows)
          if (values.isNotEmpty) ...[
            Text(label, style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final value in values)
                  DecoratedBox(
                    decoration: const ShapeDecoration(
                      color: AppColors.surfaceHigh,
                      shape: StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        value,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
      ],
    );
  }
}
