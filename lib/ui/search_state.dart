import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import 'providers.dart';

class SearchFilters {
  const SearchFilters({
    this.qualities = const {},
    this.sources = const {},
    this.ukrainianAudio = false,
    this.years = anyYears,
    this.season,
    this.addedFrom,
  });

  final Set<Quality> qualities;

  /// Порожня множина — усі джерела.
  final Set<String> sources;
  final bool ukrainianAudio;
  final Years years;
  final int? season;
  final DateTime? addedFrom;

  bool get isEmpty =>
      qualities.isEmpty &&
      sources.isEmpty &&
      !ukrainianAudio &&
      years.isAny &&
      season == null &&
      addedFrom == null;

  /// Поля, які можна скинути до null, передаються функцією.
  SearchFilters copyWith({
    Set<Quality>? qualities,
    Set<String>? sources,
    bool? ukrainianAudio,
    Years? years,
    int? Function()? season,
    DateTime? Function()? addedFrom,
  }) => SearchFilters(
    qualities: qualities ?? this.qualities,
    sources: sources ?? this.sources,
    ukrainianAudio: ukrainianAudio ?? this.ukrainianAudio,
    years: years ?? this.years,
    season: season == null ? this.season : season(),
    addedFrom: addedFrom == null ? this.addedFrom : addedFrom(),
  );
}

class SearchState {
  const SearchState({
    this.title = '',
    this.filters = const SearchFilters(),
    this.kind,
    this.sort = SortOrder.quality,
    this.result,
  });

  final String title;
  final SearchFilters filters;

  /// null — і фільми, і серіали. Вибирає серед уже знайденого: ознаку
  /// серіалу може мати лише одна з роздач, тому її видно тільки у групі.
  final TitleKind? kind;

  /// Впорядковує вже знайдене, нового запиту не потребує.
  final SortOrder sort;

  /// null — пошук ще не запускали.
  final SearchResult? result;
}

final searchProvider = NotifierProvider<SearchNotifier, SearchState>(
  SearchNotifier.new,
);

class SearchNotifier extends Notifier<SearchState> {
  StreamSubscription<SearchResult>? _subscription;

  @override
  SearchState build() {
    ref.onDispose(() => _subscription?.cancel());
    return const SearchState();
  }

  void submit(String title) => _run(title.trim(), state.filters, fresh: true);

  /// Повторює пошук, наприклад після підключення джерела.
  void refresh() => _run(state.title, state.filters, fresh: true);

  void toggleQuality(Quality quality) => _filter(
    state.filters.copyWith(
      qualities: _toggle(state.filters.qualities, quality),
    ),
  );

  void toggleSource(String id) => _filter(
    state.filters.copyWith(sources: _toggle(state.filters.sources, id)),
  );

  void setUkrainianAudio({required bool value}) =>
      _filter(state.filters.copyWith(ukrainianAudio: value));

  void setYears(Years years) => _filter(state.filters.copyWith(years: years));

  void setSeason(int? season) =>
      _filter(state.filters.copyWith(season: () => season));

  void setAddedFrom(DateTime? date) =>
      _filter(state.filters.copyWith(addedFrom: () => date));

  void setKind(TitleKind? kind) => state = SearchState(
    title: state.title,
    filters: state.filters,
    kind: kind,
    sort: state.sort,
    result: state.result,
  );

  void setSort(SortOrder sort) => state = SearchState(
    title: state.title,
    filters: state.filters,
    kind: state.kind,
    sort: sort,
    result: state.result,
  );

  void clearFilters() => _filter(const SearchFilters());

  void _filter(SearchFilters filters) => _run(state.title, filters);

  static Set<T> _toggle<T>(Set<T> values, T value) =>
      values.contains(value) ? values.difference({value}) : {...values, value};

  void _run(String title, SearchFilters filters, {bool fresh = false}) {
    _subscription?.cancel();
    _subscription = null;

    void show(SearchResult? result) => state = SearchState(
      title: title,
      filters: filters,
      kind: state.kind,
      sort: state.sort,
      result: result,
    );

    show(null);
    if (title.isEmpty) return;
    _subscription = ref
        .read(searchServiceProvider)
        .search(
          SearchQuery(
            title: title,
            qualities: filters.qualities,
            sources: filters.sources.isEmpty ? null : filters.sources,
            ukrainianAudio: filters.ukrainianAudio,
            years: filters.years,
            season: filters.season,
            addedFrom: filters.addedFrom,
          ),
          fresh: fresh,
        )
        .listen(show);
  }
}
