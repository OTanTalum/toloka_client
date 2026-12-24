import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import 'providers.dart';

class SearchFilters {
  const SearchFilters({
    this.qualities = const {},
    this.sources = const {},
    this.ukrainianAudio = false,
    this.addedFrom,
  });

  final Set<Quality> qualities;

  /// Порожня множина — усі джерела.
  final Set<String> sources;
  final bool ukrainianAudio;
  final DateTime? addedFrom;

  bool get isEmpty =>
      qualities.isEmpty &&
      sources.isEmpty &&
      !ukrainianAudio &&
      addedFrom == null;
}

class SearchState {
  const SearchState({
    this.title = '',
    this.filters = const SearchFilters(),
    this.result,
  });

  final String title;
  final SearchFilters filters;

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

  /// Повторює пошук, наприклад після підключення джерела.
  void refresh() => _run(state.title, state.filters);

  void toggleQuality(Quality quality) =>
      _filter(qualities: _toggle(state.filters.qualities, quality));

  void toggleSource(String id) =>
      _filter(sources: _toggle(state.filters.sources, id));

  void setUkrainianAudio({required bool value}) =>
      _filter(ukrainianAudio: value);

  void setAddedFrom(DateTime? date) => _run(
    state.title,
    SearchFilters(
      qualities: state.filters.qualities,
      sources: state.filters.sources,
      ukrainianAudio: state.filters.ukrainianAudio,
      addedFrom: date,
    ),
  );

  void clearFilters() => _run(state.title, const SearchFilters());

  void _filter({
    Set<Quality>? qualities,
    Set<String>? sources,
    bool? ukrainianAudio,
  }) => _run(
    state.title,
    SearchFilters(
      qualities: qualities ?? state.filters.qualities,
      sources: sources ?? state.filters.sources,
      ukrainianAudio: ukrainianAudio ?? state.filters.ukrainianAudio,
      addedFrom: state.filters.addedFrom,
    ),
  );

  static Set<T> _toggle<T>(Set<T> values, T value) =>
      values.contains(value) ? values.difference({value}) : {...values, value};

  void _run(String title, SearchFilters filters) {
    _subscription?.cancel();
    _subscription = null;

    void show(SearchResult? result) =>
        state = SearchState(title: title, filters: filters, result: result);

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
            addedFrom: filters.addedFrom,
          ),
        )
        .listen(show);
  }
}
