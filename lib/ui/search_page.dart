import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../search/sorting.dart';
import '../search/title_group.dart';
import '../sources/catalog.dart';
import '../sources/tmdb.dart';
import 'catalog_page.dart';
import 'device.dart';
import 'filter_sheet.dart';
import 'formatting.dart';
import 'home_page.dart';
import 'kind_chips.dart';
import 'library_state.dart';
import 'providers.dart';
import 'release_actions.dart';
import 'search_state.dart';
import 'sort_chip.dart';
import 'source_notice.dart';
import 'theme.dart';
import 'tiles.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  /// Кожен фільм — запит до TMDB, тож дуже довгу видачу варто звузити назвою.
  static const _factsLimit = 100;

  final _text = TextEditingController();
  final _filtersFocus = FocusNode();
  final _textFocus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _filtersFocus.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  void _submit([String? query]) {
    if (query != null) _text.text = query;
    // На телевізорі фокус має перейти до результатів, а не зникнути.
    if (ref.read(isTvProvider)) {
      FocusScope.of(context).nextFocus();
    } else {
      FocusScope.of(context).unfocus();
    }
    final title = _text.text.trim();
    ref.read(searchProvider.notifier).submit(title);
    if (title.isNotEmpty) ref.read(libraryProvider.notifier).saveQuery(title);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(searchProvider);
    ref.listen(homeTabProvider, (_, tab) {
      if (tab != HomeTab.search || !ref.read(isDesktopProvider)) return;
      // Схований розділ отримує фокус лише в наступному кадрі.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _textFocus.requestFocus();
      });
    });
    final tv = ref.watch(isTvProvider);
    final edge = TileMetrics.of(context, tv: tv).edge;
    // Без назви трекерам нема чого шукати, а каталогу досить фільтрів.
    final catalog =
        state.title.isEmpty &&
        state.filters.describeCatalog &&
        ref.watch(tmdbProvider) != null;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          scrollCacheExtent: catalog
              ? CatalogGrid.cacheExtent(tv: tv)
              : const ScrollCacheExtent.pixels(600),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(edge, 16, edge, 0),
              sliver: SliverToBoxAdapter(
                child: _controls(state, catalog: catalog),
              ),
            ),
            if (catalog) ..._catalog(state, edge) else ..._results(state, edge),
          ],
        ),
      ),
    );
  }

  Widget _controls(SearchState state, {required bool catalog}) {
    final notifier = ref.read(searchProvider.notifier);
    final names = {
      for (final s in ref.watch(sourcesProvider)) s.id: s.displayName,
    };
    // Оцінки знає лише TMDB.
    final rated = ref.watch(tmdbProvider) != null;
    void move(TraversalDirection direction) =>
        FocusManager.instance.primaryFocus?.focusInDirection(direction);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CallbackShortcuts(
          // Інакше поле вводу не відпускає фокус пульта.
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                move(TraversalDirection.down),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                move(TraversalDirection.up),
          },
          child: TextField(
            controller: _text,
            focusNode: _textFocus,
            // З клавіатурою можна одразу писати.
            autofocus: ref.watch(isDesktopProvider),
            textInputAction: TextInputAction.search,
            // Стандартна дія повертає фокус у меню телевізора.
            onEditingComplete: () {},
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: 'Фільм або серіал',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: 'Шукати',
                icon: const Icon(Icons.arrow_forward),
                onPressed: _submit,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // На широкому екрані фільтри стоять поруч із перемикачем.
        Wrap(
          spacing: 24,
          runSpacing: 4,
          children: [
            KindChips(
              all: !catalog,
              selected: catalog ? _catalogKind(state) : state.kind,
              onSelected: notifier.setKind,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ActionChip(
                  focusNode: _filtersFocus,
                  avatar: const Icon(Icons.tune, size: 18),
                  label: const Text('Фільтри'),
                  onPressed: () {
                    // Інакше після закриття панелі фокус отримує поле вводу
                    // й з'являється клавіатура.
                    _filtersFocus.requestFocus();
                    showFilters(context);
                  },
                ),
                SortChip(
                  options: [
                    for (final order in SortOrder.values)
                      if (catalog
                          ? order.inCatalog
                          : order != SortOrder.rating || rated)
                        order,
                  ],
                  selected: catalog ? _catalogSort(state) : state.sort,
                  onSelected: notifier.setSort,
                ),
                for (final id in state.filters.genres)
                  _active(filmGenres[id]!, () => notifier.toggleGenre(id)),
                for (final keyword in state.filters.keywords)
                  _active(keyword.name, () => notifier.toggleKeyword(keyword)),
                for (final quality in state.filters.qualities)
                  _active(quality.label, () => notifier.toggleQuality(quality)),
                if (state.filters.ukrainianAudio)
                  _active(
                    'Українська',
                    () => notifier.setUkrainianAudio(value: false),
                  ),
                if (state.filters.years case final years when !years.isAny)
                  _active(
                    years.from == years.to
                        ? 'Рік: ${years.from}'
                        : 'Роки: ${formatYears(years)}',
                    () => notifier.setYears(anyYears),
                  ),
                if (state.filters.season case final season?)
                  _active('Сезон $season', () => notifier.setSeason(null)),
                if (state.filters.addedFrom case final date?)
                  _active(
                    'Від ${formatDate(date)}',
                    () => notifier.setAddedFrom(null),
                  ),
                for (final id in state.filters.sources)
                  _active(names[id] ?? id, () => notifier.toggleSource(id)),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _active(String label, VoidCallback onRemove) => InputChip(
    label: Text(label),
    selected: true,
    showCheckmark: false,
    labelStyle: const TextStyle(
      color: AppColors.background,
      fontWeight: FontWeight.w700,
    ),
    deleteIconColor: AppColors.background,
    deleteButtonTooltipMessage: 'Прибрати фільтр',
    onPressed: onRemove,
    onDeleted: onRemove,
  );

  /// Каталог має окремі списки фільмів і серіалів, разом їх не впорядкувати.
  static TitleKind _catalogKind(SearchState state) =>
      state.kind ?? TitleKind.film;

  static SortOrder _catalogSort(SearchState state) =>
      state.sort.inCatalog ? state.sort : SortOrder.newest;

  List<Widget> _catalog(SearchState state, double edge) {
    final filters = state.filters;
    final kind = _catalogKind(state);
    final genres = [
      for (final id in filters.genres)
        matchingGenres(id, from: TitleKind.film, to: kind),
    ];
    if (genres.any((ids) => ids.isEmpty)) {
      return [_message('Для серіалів TMDB не має такого жанру')];
    }
    return [
      if (filters.describeReleases)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
          sliver: const SliverToBoxAdapter(
            child: Text(
              'Якість, звук, сезон, джерело й дата роздачі діють, лише коли '
              'введено назву.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
        ),
      CatalogGrid(
        query: CatalogQuery(
          kind: kind,
          genres: {for (final ids in genres) ...ids},
          keywords: {for (final keyword in filters.keywords) keyword.id},
          years: filters.years,
          sort: _catalogSort(state),
        ),
      ),
    ];
  }

  /// Відбирає за жанрами й словами та впорядковує. TMDB питається, лише коли
  /// це потрібно. [checked] — скільки з [total] уже перевірено, [unknown] —
  /// скільки з них TMDB не впізнав.
  ({List<TitleGroup> groups, int checked, int total, int unknown}) _arrange(
    List<TitleGroup> groups,
    SearchState state,
  ) {
    final SearchFilters(:genres, :keywords) = state.filters;
    final filtered = genres.isNotEmpty || keywords.isNotEmpty;
    if (!filtered && state.sort != SortOrder.rating) {
      return (
        groups: sortGroups(groups, state.sort),
        checked: 0,
        total: 0,
        unknown: 0,
      );
    }
    final wanted = {for (final keyword in keywords) keyword.id};
    final facts = <TitleGroup, CatalogFacts>{};
    var checked = 0;
    var unknown = 0;
    final asked = groups.take(_factsLimit).toList();
    for (final group in asked) {
      final found = ref.watch(
        catalogFactsProvider(
          FactsRequest(group, keywords: keywords.isNotEmpty),
        ),
      );
      if (found.isLoading) continue;
      checked++;
      if (found.value case final value?) {
        facts[group] = value;
      } else {
        unknown++;
      }
    }
    return (
      groups: sortGroups(
        [
          for (final group in filtered ? asked : groups)
            if (!filtered ||
                switch (facts[group]) {
                  null => false,
                  final found => matchesFacts(
                    found,
                    kind: group.kind,
                    genres: genres,
                    keywords: wanted,
                  ),
                })
              group,
        ],
        state.sort,
        rating: (group) => facts[group]?.rating,
      ),
      checked: checked,
      total: asked.length,
      unknown: unknown,
    );
  }

  List<Widget> _results(SearchState state, double edge) {
    final result = state.result;
    if (result == null) return [_recent(edge)];
    final all = [
      for (final group in groupReleases(result.releases))
        if (state.kind == null || group.kind == state.kind) group,
    ];
    final (:groups, :checked, :total, :unknown) = _arrange(all, state);
    final checking = checked < total;
    final filtered =
        state.filters.genres.isNotEmpty || state.filters.keywords.isNotEmpty;
    return [
      for (final report in result.sources)
        if (report.status.isError)
          SliverToBoxAdapter(child: SourceNotice(report: report)),
      if (groups.isEmpty)
        _message(
          checking
              ? 'Перевіряємо за TMDB: $checked з $total…'
              : result.isComplete
              ? [
                  'Нічого не знайдено',
                  if (filtered && unknown > 0) 'TMDB не впізнав: $unknown',
                ].join('. ')
              : 'Шукаємо…',
        )
      else ...[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
          sliver: SliverToBoxAdapter(
            child: Text(
              [
                'Знайдено: ${groups.length}',
                if (checking) 'перевіряємо за TMDB: $checked з $total',
                if (filtered && !checking && unknown > 0)
                  'TMDB не впізнав: $unknown',
                if (filtered && all.length > total)
                  'перевірено перші $total, уточніть назву',
                if (!result.isComplete)
                  'шукаємо далі…'
                else if (result.truncated ||
                    result.sources.any((s) => s.hasMore && !s.status.isError))
                  'показано не всі результати, уточніть назву'
                else if (result.isPartial)
                  'показано не всі результати',
              ].join(' · '),
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
        ),
        PosterSliverGrid(
          groups: groups,
          heroPrefix: 'search',
          onTap: (group, tag) => ref.openTitle(
            group,
            heroTag: tag,
            // Фільтри, збої джерел і незавантажені сторінки могли сховати
            // частину роздач.
            complete:
                result.isComplete && !result.isPartial && state.filters.isEmpty,
          ),
        ),
      ],
    ];
  }

  Widget _recent(double edge) {
    final queries = ref.watch(libraryProvider).value?.queries ?? const [];
    if (queries.isEmpty) {
      return _message(
        ref.watch(tmdbProvider) == null
            ? 'Введіть назву фільму або серіалу'
            : 'Введіть назву або виберіть жанр у фільтрах',
      );
    }
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(edge, 24, edge, 24),
      sliver: SliverList.list(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Останні запити',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              TextButton(
                onPressed: ref.read(libraryProvider.notifier).clearQueries,
                child: const Text('Очистити'),
              ),
            ],
          ),
          for (final query in queries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history),
              title: Text(query),
              onTap: () => _submit(query),
            ),
        ],
      ),
    );
  }

  Widget _message(String text) => SliverFillRemaining(
    hasScrollBody: false,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary),
        ),
      ),
    ),
  );
}
