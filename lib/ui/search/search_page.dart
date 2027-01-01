import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/sorting.dart';
import '../../search/title_group.dart';
import '../../search/title_parser.dart';
import '../../sources/availability.dart';
import '../../sources/catalog.dart';
import '../../sources/release_source.dart';
import '../../sources/tmdb.dart';
import '../../sources/installed_module.dart';
import '../../sources/source_module.dart';
import '../../torrent/own_torrents.dart';
import '../../torrent/torrent_data.dart';
import '../common/catalog_tile.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../common/formatting.dart';
import '../common/kind_chips.dart';
import '../common/remote_field.dart';
import '../common/source_notice.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../home/home_page.dart';
import '../library/library_state.dart';
import '../providers.dart';
import '../title/release_actions.dart';
import 'catalog_page.dart';
import 'filter_sheet.dart';
import 'search_state.dart';
import 'sort_chip.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  /// Кожен фільм — запит до TMDB, тож дуже довгу видачу варто звузити назвою.
  static const _factsLimit = 100;

  /// Скільки груп, яких каталог не знайшов за назвою, упізнати за номером.
  static const _identifyLimit = 30;

  /// Непоміченого фільму може бути десятки, а нижче ще є роздачі.
  static const _missingLimit = 12;

  final _text = TextEditingController();

  /// Знайдене плитками вже після спільного пошуку.
  final _late = <CatalogRequest, TitleGroup>{};
  bool _allMissing = false;

  /// Фільми, чию наявність після цього пошуку вже збережено.
  final _remembered = <CatalogRequest>{};
  final _filtersFocus = FocusNode();
  final _textFocus = FocusNode();

  @override
  void dispose() {
    _opening?.cancel();
    _text.dispose();
    _filtersFocus.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  CancelSignal? _opening;

  Future<void> _openDirect(DirectDownload download) async {
    final cancel = CancelSignal();
    _opening = cancel;
    try {
      final data = await download(ref.read(dioProvider), cancel);
      if (!mounted || cancel.isCancelled) return;
      if (data is! TorrentFileData || data.bytes.length > OwnTorrents.maxBytes) {
        throw const FormatException();
      }
      final release = ownRelease(data);
      await ref.read(ownTorrentsProvider).save(release, data.bytes);
      if (!mounted || cancel.isCancelled) return;
      _text.clear();
      await ref.watchRelease(groupReleases([release]).single, release);
    } catch (_) {
      if (mounted && !cancel.isCancelled) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Не вдалося відкрити торент. Перевірте посилання або виберіть завантажений .torrent.'),
        ));
      }
    } finally {
      if (identical(_opening, cancel)) _opening = null;
    }
  }

  void _submit([String? query]) {
    if (query != null) _text.text = query;
    // На телевізорі фокус має перейти до результатів, а не зникнути.
    if (ref.read(isTvProvider)) {
      FocusScope.of(context).nextFocus();
    } else {
      // Саме з поля: інакше після повернення з фільму воно знову отримає
      // фокус і прокрутить результати нагору.
      _textFocus.unfocus();
    }
    final title = _text.text.trim();
    _opening?.cancel();
    // Пряме посилання не потрапляє до інших трекерів, TMDB та історії пошуку.
    final download = installedModule.resolve(title);
    if (download != null) {
      unawaited(_openDirect(download));
      return;
    }
    setState(() {
      _late.clear();
      _remembered.clear();
      _allMissing = false;
    });
    // Після збою той самий запит має спробувати ще раз.
    ref.invalidate(catalogSearchProvider(title));
    ref.read(searchProvider.notifier).submit(title);
    if (title.isNotEmpty) ref.read(libraryProvider.notifier).saveQuery(title);
  }

  /// Питає сайти знову, хоча відповідь ще збережено.
  void _refresh() {
    setState(() {
      _late.clear();
      _remembered.clear();
    });
    ref.read(searchProvider.notifier).refresh();
  }

  /// Знайдене пошуком не доведеться шукати окремо на інших екранах.
  void _remember(List<CatalogMatch> matches) {
    final store = ref.read(libraryStoreProvider);
    for (final (:title, :group) in matches) {
      if (group != null && _remembered.add(CatalogRequest(title))) {
        unawaited(store.saveAvailability(title, group.releases));
      }
    }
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
          // Плитка каталогу може коштувати запиту до трекера.
          scrollCacheExtent: ref.watch(tmdbProvider) != null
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
    // Оцінки відомі лише для фільмів, які впізнав TMDB.
    final rated = ref.watch(tmdbProvider) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RemoteField(
          controller: _text,
          focusNode: _textFocus,
          // З клавіатурою можна одразу писати.
          autofocus: ref.watch(isDesktopProvider),
          textInputAction: TextInputAction.search,
          // Фокус переводить _submit.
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
                  avatar: const ChipIcon(Icons.tune),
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
                          : rated ||
                                (order != SortOrder.rating &&
                                    order != SortOrder.imdb &&
                                    order != SortOrder.match))
                        order,
                  ],
                  selected: catalog
                      ? _catalogSort(state)
                      : rated || state.sort != SortOrder.match
                      ? state.sort
                      : SortOrder.quality,
                  onSelected: notifier.setSort,
                ),
                if (state.result != null)
                  ActionChip(
                    avatar: const ChipIcon(Icons.refresh),
                    label: const Text('Оновити'),
                    tooltip: 'Пошукати на трекерах знову',
                    onPressed: _refresh,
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

  /// Впорядковує за IMDb, коли відомі всі оцінки: інакше плитки стрибали б
  /// з кожною відповіддю. Питає не більш як про [_factsLimit].
  ({List<T> items, int checked, int total, int failed}) _byImdb<T>(
    List<T> items,
    AsyncValue<double?> Function(T item) scoreOf,
  ) {
    final asked = items.take(_factsLimit).toList();
    final scores = [for (final item in asked) scoreOf(item)];
    final checked = scores.where((s) => !s.isLoading).length;
    final rows = [
      for (final (index, item) in items.indexed)
        (item: item, score: index < asked.length ? scores[index].value : null),
    ];
    return (
      items: checked < asked.length
          ? items
          : [
              for (final row in sortByKeys(rows, (r) => [r.score ?? -1]))
                row.item,
            ],
      checked: checked,
      total: asked.length,
      failed: scores.where((s) => s.hasError).length,
    );
  }

  /// Відбирає та впорядковує фільми каталогу.
  /// [checking] — ключові слова ще не для всіх відомі.
  ({List<CatalogMatch> titles, bool checking}) _arrangeTitles(
    List<CatalogMatch> matches,
    SearchState state,
  ) {
    final filters = state.filters;
    final wanted = {for (final keyword in filters.keywords) keyword.id};
    var checking = false;

    bool fits(CatalogMatch match) {
      final (:title, :group) = match;
      if (state.kind != null && title.kind != state.kind) return false;
      if (group == null) {
        // Властивості роздач відомі лише для знайдених. Без постера й роздач
        // плитка нічого не каже.
        if (filters.describeReleases ||
            title.artwork.poster == null ||
            !filters.years.contains(title.year)) {
          return false;
        }
      }
      final fitsGenres = matchesFacts(
        (genres: title.genres, rating: title.rating, keywords: const {}),
        kind: title.kind,
        genres: filters.genres,
        keywords: const {},
      );
      if (!fitsGenres) return false;
      if (wanted.isEmpty) return true;
      final keywords = ref.watch(titleKeywordsProvider(CatalogRequest(title)));
      if (keywords.isLoading) checking = true;
      return keywords.value?.any(wanted.contains) ?? false;
    }

    final titles = sortMatches(
      matches.where(fits).toList(),
      state.sort,
      group: (m) => m.group,
      year: (m) => m.title.year,
      rating: (m) => m.title.rating,
    );
    return (titles: titles, checking: checking);
  }

  List<Widget> _results(SearchState state, double edge) {
    final result = state.result;
    if (result == null) return [_recent(edge)];
    final catalog = ref.watch(catalogSearchProvider(state.title));
    // Спершу каталог: знайдене на трекерах лише доповнює його.
    if (catalog.isLoading && !catalog.hasValue) return [_message('Шукаємо…')];
    var matched = matchCatalog(
      catalog.value ?? const [],
      groupReleases(result.releases),
    );
    if (result.isComplete) {
      // Роздача під іншою назвою того самого фільму: «Jaguar» і «Ягуар».
      final asked = {
        for (final group in matched.others.take(_identifyLimit))
          if (group.releases.any(isVideo))
            group: ref
                .watch(catalogTitleProvider(ArtworkRequest(group)))
                .value,
      };
      matched = mergeMatches(matched, (group) => asked[group]);
    }
    // З фільтрами видно лише частину роздач.
    if (result.isComplete && state.filters.isEmpty) _remember(matched.titles);
    var (:titles, checking: checkingTitles) = _arrangeTitles(
      matched.titles,
      state,
    );
    final all = [
      for (final group in matched.others)
        if (state.kind == null || group.kind == state.kind) group,
    ];
    var (:groups, :checked, :total, :unknown) = _arrange(all, state);
    final checking = checked < total;
    final imdb = state.sort == SortOrder.imdb;
    String? imdbStatus;
    if (imdb) {
      final byTitle = _byImdb(
        titles,
        (m) => ref.watch(titleImdbProvider(CatalogRequest(m.title))),
      );
      final byGroup = _byImdb(
        groups,
        (group) => ref.watch(groupImdbProvider(ArtworkRequest(group))),
      );
      titles = byTitle.items;
      groups = byGroup.items;
      final done = byTitle.checked + byGroup.checked;
      final asked = byTitle.total + byGroup.total;
      final failed = byTitle.failed + byGroup.failed;
      imdbStatus = done < asked
          ? 'перевіряємо оцінки IMDb: $done з $asked'
          : failed == 0
          ? null
          : failed == asked
          ? 'оцінки IMDb недоступні'
          : 'без оцінки IMDb через збій: $failed';
    }
    String? note(TmdbTitle title) => imdb
        ? imdbNote(ref.watch(titleImdbProvider(CatalogRequest(title))).value)
        : null;
    final available = <CatalogMatch>[];
    final missing = <TmdbTitle>[];
    for (final (:title, :group) in titles) {
      final known = group ?? _late[CatalogRequest(title)];
      known == null
          ? missing.add(title)
          : available.add((title: title, group: known));
    }
    final shown = _allMissing ? missing.length : _missingLimit;
    // «Немає» від архіву старого кіно нічого не каже про решту фільмів.
    final partial = {
      for (final s in ref.watch(sourcesProvider).whereType<PartialSource>())
        s.id,
    };
    final answered = result.sources.any(
      (s) => !s.status.isError && !partial.contains(s.sourceId),
    );
    // Фільтри, збої джерел і незавантажені сторінки могли сховати
    // частину роздач.
    final complete = result.isExhaustive && state.filters.isEmpty;
    final unread = result.sources.any((s) => s.hasMore && !s.status.isError);
    final canContinue =
        unread && state.pages < ref.watch(searchServiceProvider).maxPages;
    final filtered =
        state.filters.genres.isNotEmpty || state.filters.keywords.isNotEmpty;
    return [
      for (final report in result.sources)
        if (report.status.isError)
          SliverToBoxAdapter(child: SourceNotice(report: report)),
      if (groups.isEmpty && titles.isEmpty && canContinue) _more(edge),
      if (groups.isEmpty && titles.isEmpty)
        _message(
          checking
              ? 'Перевіряємо за TMDB: $checked з $total…'
              : checkingTitles
              ? 'Перевіряємо за TMDB…'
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
                'Знайдено: ${titles.length + groups.length}',
                if (catalog.hasError) 'TMDB не відповідає',
                if (checking) 'перевіряємо за TMDB: $checked з $total',
                ?imdbStatus,
                if (filtered && !checking && unknown > 0)
                  'TMDB не впізнав: $unknown',
                if (filtered && all.length > total)
                  'перевірено перші $total, уточніть назву',
                if (!result.isComplete)
                  titles.isEmpty ? 'шукаємо далі…' : 'шукаємо на трекерах…'
                else if (canContinue)
                  'на трекерах є ще'
                else if (result.truncated || unread)
                  'показано не всі результати, уточніть назву'
                else if (result.isPartial)
                  'показано не всі результати',
              ].join(' · '),
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
        ),
        if (available.isNotEmpty) ...[
          _heading('Можна дивитися', available.length, edge),
          PosterGrid(
            itemCount: available.length,
            itemBuilder: (_, index) {
              final (:title, :group) = available[index];
              return CatalogTile(
                key: ValueKey((title.kind, title.id)),
                title: title,
                heroPrefix: 'search',
                note: note(title),
                found: group,
                complete: complete && !_late.containsKey(CatalogRequest(title)),
              );
            },
          ),
        ],
        if (missing.isNotEmpty) ...[
          _heading(
            !result.isComplete
                ? 'Шукаємо на трекерах'
                : answered
                ? 'Поки не подивитися'
                : 'Наявність невідома',
            missing.length,
            edge,
          ),
          PosterGrid(
            itemCount: min(shown, missing.length),
            itemBuilder: (_, index) {
              final title = missing[index];
              return CatalogTile(
                key: ValueKey((title.kind, title.id)),
                title: title,
                heroPrefix: 'search',
                note: note(title),
                searching: !result.isComplete,
                onFound: (group) =>
                    setState(() => _late[CatalogRequest(title)] = group),
              );
            },
          ),
          if (missing.length > shown)
            SliverToBoxAdapter(
              child: Center(
                child: TextButton(
                  onPressed: () => setState(() => _allMissing = true),
                  child: Text('Показати ще ${missing.length - shown}'),
                ),
              ),
            ),
        ],
        if (titles.isNotEmpty && groups.isNotEmpty)
          _heading('Ще на трекерах', groups.length, edge),
        if (groups.isNotEmpty)
          PosterSliverGrid(
            groups: groups,
            heroPrefix: 'search',
            onTap: (group, tag) =>
                ref.openTitle(group, heroTag: tag, complete: complete),
          ),
        if (canContinue) _more(edge),
      ],
    ];
  }

  /// Наступні сторінки трекерів: зазвичай потрібне вже на перших.
  Widget _more(double edge) => SliverPadding(
    padding: EdgeInsets.fromLTRB(edge, 16, edge, 24),
    sliver: SliverToBoxAdapter(
      child: Center(
        child: OutlinedButton(
          onPressed: ref.read(searchProvider.notifier).more,
          child: const Text('Шукати далі'),
        ),
      ),
    ),
  );

  Widget _heading(String text, int count, double edge) => SliverPadding(
    padding: EdgeInsets.fromLTRB(edge, 20, edge, 0),
    sliver: SliverToBoxAdapter(
      child: Semantics(
        header: true,
        child: Text.rich(
          TextSpan(
            text: text,
            children: [
              TextSpan(
                text: '  $count',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
    ),
  );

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
            FocusFrame(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history),
                title: Text(query),
                onTap: () => _submit(query),
              ),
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
