import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import 'providers.dart';

class SearchState {
  const SearchState({
    this.title = '',
    this.qualities = const {},
    this.addedFrom,
    this.result,
  });

  final String title;
  final Set<Quality> qualities;
  final DateTime? addedFrom;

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

  void submit(String title) =>
      _run(title.trim(), state.qualities, state.addedFrom);

  /// Повторює пошук, наприклад після підключення джерела.
  void refresh() => _run(state.title, state.qualities, state.addedFrom);

  void toggleQuality(Quality quality) {
    final next = {...state.qualities};
    if (!next.remove(quality)) next.add(quality);
    _run(state.title, next, state.addedFrom);
  }

  void setAddedFrom(DateTime? date) => _run(state.title, state.qualities, date);

  void _run(String title, Set<Quality> qualities, DateTime? addedFrom) {
    _subscription?.cancel();
    _subscription = null;

    void show(SearchResult? result) => state = SearchState(
      title: title,
      qualities: qualities,
      addedFrom: addedFrom,
      result: result,
    );

    show(null);
    if (title.isEmpty) return;
    _subscription = ref
        .read(searchServiceProvider)
        .search(
          SearchQuery(title: title, qualities: qualities, addedFrom: addedFrom),
        )
        .listen(show);
  }
}
