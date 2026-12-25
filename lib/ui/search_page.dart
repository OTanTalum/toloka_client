import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../search/sorting.dart';
import '../search/title_group.dart';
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
    final edge = TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(edge, 16, edge, 0),
              sliver: SliverToBoxAdapter(child: _controls(state)),
            ),
            ..._results(state, edge),
          ],
        ),
      ),
    );
  }

  Widget _controls(SearchState state) {
    final notifier = ref.read(searchProvider.notifier);
    final names = {
      for (final s in ref.watch(sourcesProvider)) s.id: s.displayName,
    };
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
            KindChips(selected: state.kind, onSelected: notifier.setKind),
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
                  options: const [
                    SortOrder.quality,
                    SortOrder.newest,
                    SortOrder.popular,
                    SortOrder.added,
                  ],
                  selected: state.sort,
                  onSelected: notifier.setSort,
                ),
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

  List<Widget> _results(SearchState state, double edge) {
    final result = state.result;
    if (result == null) return [_recent(edge)];
    final groups = sortGroups([
      for (final group in groupReleases(result.releases))
        if (state.kind == null || group.kind == state.kind) group,
    ], state.sort);
    return [
      for (final report in result.sources)
        if (report.status.isError)
          SliverToBoxAdapter(child: SourceNotice(report: report)),
      if (groups.isEmpty)
        _message(result.isComplete ? 'Нічого не знайдено' : 'Шукаємо…')
      else ...[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
          sliver: SliverToBoxAdapter(
            child: Text(
              [
                'Знайдено: ${groups.length}',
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
    if (queries.isEmpty) return _message('Введіть назву фільму або серіалу');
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
