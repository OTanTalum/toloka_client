import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../advisor/film_advisor.dart';
import '../advisor/similarity.dart';
import '../search/models.dart';
import '../sources/release_source.dart';
import '../sources/tmdb.dart';
import 'library_state.dart';
import 'providers.dart';

class AdvisorState {
  const AdvisorState({
    this.picks = const [],
    this.preferences = const {},
    this.running = false,
    this.step,
    this.ranking,
    this.failure,
  });

  /// Вибрані фільми, до [FilmAdvisor.maxPicks].
  final List<TmdbTitle> picks;
  final Preferences preferences;
  final bool running;

  /// Перебіг підбору. null — дані вибраних фільмів ще завантажуються.
  final AdvisorStep? step;

  /// Знайдені фільми від найсхожішого. null — ще не підбирали.
  final List<FilmMatch>? ranking;
  final SourceStatus? failure;

  bool get isFull => picks.length >= FilmAdvisor.maxPicks;

  bool isPicked(TmdbTitle title) => picks.any((p) => p.id == title.id);
}

final advisorProvider = NotifierProvider<AdvisorNotifier, AdvisorState>(
  AdvisorNotifier.new,
);

class AdvisorNotifier extends Notifier<AdvisorState> {
  static const _shown = 40;

  CancelSignal? _cancel;

  @override
  AdvisorState build() {
    // З іншим ключем каталогу запущений підбір уже нічого не дасть.
    ref.watch(tmdbProvider);
    ref.onDispose(() => _cancel?.cancel());
    return const AdvisorState();
  }

  /// Додає фільм або прибирає вже вибраний. Шостий не додається.
  void toggle(TmdbTitle title) {
    final picked = state.isPicked(title);
    if (!picked && state.isFull) return;
    state = AdvisorState(
      picks: [
        for (final p in state.picks)
          if (p.id != title.id) p,
        if (!picked) title,
      ],
      preferences: state.preferences,
    );
  }

  Future<void> start() async {
    final tmdb = ref.read(tmdbProvider);
    if (tmdb == null || state.picks.isEmpty || state.running) return;
    final AdvisorState(:picks, :preferences) = state;
    final cancel = _cancel = CancelSignal();
    state = AdvisorState(picks: picks, preferences: preferences, running: true);
    try {
      final steps = FilmAdvisor(tmdb).recommend(picks, cancel: cancel);
      await for (final step in steps) {
        if (cancel.isCancelled) return;
        final matches = step.matches;
        state = AdvisorState(
          picks: picks,
          preferences: preferences,
          running: matches == null,
          step: step,
          ranking: matches == null ? null : _rank(matches, preferences),
        );
      }
    } on SourceException catch (e) {
      if (cancel.isCancelled) return;
      state = AdvisorState(
        picks: picks,
        preferences: preferences,
        failure: e.status,
      );
    }
  }

  /// Список пересортовується на місці, без нових запитів.
  void setImportance(Trait trait, Importance importance) {
    final preferences = {...state.preferences, trait: importance};
    final matches = state.step?.matches;
    state = AdvisorState(
      picks: state.picks,
      preferences: preferences,
      step: state.step,
      ranking: matches == null ? null : _rank(matches, preferences),
    );
  }

  /// Повертає до вибору фільмів. false — він уже на екрані.
  bool back() {
    if (!state.running && state.ranking == null) return false;
    _cancel?.cancel();
    state = AdvisorState(picks: state.picks, preferences: state.preferences);
    return true;
  }

  static List<FilmMatch> _rank(
    List<FilmMatch> matches,
    Preferences preferences,
  ) => rankFilms(matches, preferences).take(_shown).toList();
}

/// Фільми за назвою. Порожня назва — порожній список.
final advisorSearchProvider = FutureProvider.autoDispose
    .family<List<TmdbTitle>, String>((ref, query) async {
      final tmdb = ref.watch(tmdbProvider);
      if (query.isEmpty || tmdb == null) return const [];
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      // Доки людина друкує, запиту немає.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (cancel.isCancelled) return const [];
      final found = await tmdb.searchFilms(query, cancel: cancel);
      return [for (final film in found) film.title];
    }, retry: (_, _) => null);

/// Відомі фільми, з яких легко почати вибір.
final popularFilmsProvider = FutureProvider<List<TmdbTitle>>((ref) async {
  final cancel = CancelSignal();
  ref.onDispose(cancel.cancel);
  final found = await ref.watch(tmdbProvider)?.discoverFilms(const {
    'sort_by': 'vote_count.desc',
  }, cancel: cancel);
  return [for (final film in found ?? const []) film.title];
}, retry: (_, _) => null);

/// Переглянуті й обрані фільми, знайдені в каталозі.
final ownFilmsProvider = FutureProvider.autoDispose<List<TmdbTitle>>((
  ref,
) async {
  const limit = 12;
  final tmdb = ref.watch(tmdbProvider);
  final library = await ref.watch(libraryProvider.future);
  if (tmdb == null || !ref.mounted) return const [];
  final cancel = CancelSignal();
  ref.onDispose(cancel.cancel);
  final groups = [
    for (final entry in library.titles) entry.group,
    ...library.favoriteTitles,
  ].where((group) => group.kind == TitleKind.film);
  final found = <int, TmdbTitle>{};
  for (final group in groups.take(limit)) {
    try {
      final title = await tmdb.findTitle(group, cancel: cancel);
      if (title != null) found[title.id] = title;
    } on SourceException {
      // Без одного фільму підказка лишається корисною.
    }
  }
  return found.values.toList();
}, retry: (_, _) => null);
