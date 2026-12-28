import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/search_service.dart';
import '../../sources/tmdb.dart';
import '../providers.dart';

class SearchFilters {
  const SearchFilters({
    this.genres = const {},
    this.keywords = const {},
    this.qualities = const {},
    this.sources = const {},
    this.ukrainianAudio = false,
    this.years = anyYears,
    this.season,
    this.addedFrom,
  });

  /// Номери з переліку жанрів фільмів у TMDB. Потрібні всі.
  final Set<int> genres;

  /// Досить одного з них.
  final Set<TmdbTag> keywords;
  final Set<Quality> qualities;

  /// Порожня множина — усі джерела.
  final Set<String> sources;
  final bool ukrainianAudio;
  final Years years;
  final int? season;
  final DateTime? addedFrom;

  bool get isEmpty =>
      genres.isEmpty &&
      keywords.isEmpty &&
      qualities.isEmpty &&
      sources.isEmpty &&
      !ukrainianAudio &&
      years.isAny &&
      season == null &&
      addedFrom == null;

  /// Чи є за чим шукати в каталозі без назви.
  bool get describeCatalog =>
      genres.isNotEmpty || keywords.isNotEmpty || !years.isAny;

  /// Чи є умови, про які каталог нічого не знає.
  bool get describeReleases =>
      qualities.isNotEmpty ||
      sources.isNotEmpty ||
      ukrainianAudio ||
      season != null ||
      addedFrom != null;

  /// Поля, які можна скинути до null, передаються функцією.
  SearchFilters copyWith({
    Set<int>? genres,
    Set<TmdbTag>? keywords,
    Set<Quality>? qualities,
    Set<String>? sources,
    bool? ukrainianAudio,
    Years? years,
    int? Function()? season,
    DateTime? Function()? addedFrom,
  }) => SearchFilters(
    genres: genres ?? this.genres,
    keywords: keywords ?? this.keywords,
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
    this.sort = SortOrder.match,
    this.pages = SearchService.pageStep,
    this.result,
  });

  final String title;
  final SearchFilters filters;

  /// null — і фільми, і серіали. Вибирає серед уже знайденого: ознаку
  /// серіалу може мати лише одна з роздач, тому її видно тільки у групі.
  final TitleKind? kind;

  /// Впорядковує вже знайдене, нового запиту не потребує.
  final SortOrder sort;

  /// Скільки сторінок брати з кожного джерела.
  final int pages;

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

  void submit(String title) => _run(title.trim(), state.filters);

  /// Питає сайти знову, наприклад після підключення джерела.
  void refresh() => _run(state.title, state.filters, fresh: true);

  /// Довантажує наступні сторінки, лишаючи знайдене на екрані.
  void more() => _run(
    state.title,
    state.filters,
    pages: state.pages + SearchService.pageStep,
    before: state.result,
  );

  void toggleGenre(int id) => _filter(
    state.filters.copyWith(genres: _toggle(state.filters.genres, id)),
  );

  void toggleKeyword(TmdbTag keyword) => _filter(
    state.filters.copyWith(keywords: _toggle(state.filters.keywords, keyword)),
  );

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
    pages: state.pages,
    result: state.result,
  );

  void setSort(SortOrder sort) => state = SearchState(
    title: state.title,
    filters: state.filters,
    kind: state.kind,
    sort: sort,
    pages: state.pages,
    result: state.result,
  );

  void clearFilters() => _filter(const SearchFilters());

  void _filter(SearchFilters filters) =>
      _run(state.title, filters, pages: state.pages);

  static Set<T> _toggle<T>(Set<T> values, T value) =>
      values.contains(value) ? values.difference({value}) : {...values, value};

  void _run(
    String title,
    SearchFilters filters, {
    bool fresh = false,
    int pages = SearchService.pageStep,
    SearchResult? before,
  }) {
    _subscription?.cancel();
    _subscription = null;

    void show(SearchResult? result) => state = SearchState(
      title: title,
      filters: filters,
      kind: state.kind,
      sort: state.sort,
      pages: pages,
      result: result,
    );

    show(before);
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
          pages: pages,
        )
        .listen((result) {
          // Вже показане читається з кешу сторінка за сторінкою.
          if (result.isComplete ||
              result.releases.length >= (before?.releases.length ?? 0)) {
            show(result);
          }
        });
  }
}
