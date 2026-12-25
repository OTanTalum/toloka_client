import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../advisor/film_advisor.dart';
import '../../advisor/similarity.dart';
import '../../search/models.dart';
import '../../sources/release_source.dart';
import '../../sources/tmdb.dart';
import '../library/library_state.dart';
import '../providers.dart';

class AdvisorState {
  const AdvisorState({
    this.picks = const [],
    this.preferences = const {},
    this.running = false,
    this.step,
    this.ranking,
    this.kind,
    this.failure,
  });

  /// Вибрані фільми й серіали, до [FilmAdvisor.maxPicks].
  final List<TmdbTitle> picks;
  final Preferences preferences;
  final bool running;

  /// Перебіг підбору. null — дані вибраного ще завантажуються.
  final AdvisorStep? step;

  /// Знайдене від найсхожішого. null — ще не підбирали.
  final List<FilmMatch>? ranking;

  /// Що показувати в результатах. null — і фільми, і серіали.
  final TitleKind? kind;
  final SourceStatus? failure;

  bool get isFull => picks.length >= FilmAdvisor.maxPicks;

  bool isPicked(TmdbTitle title) => picks.any((p) => _same(p, title));

  static bool _same(TmdbTitle a, TmdbTitle b) =>
      a.id == b.id && a.kind == b.kind;
}

final advisorProvider = NotifierProvider<AdvisorNotifier, AdvisorState>(
  AdvisorNotifier.new,
);

class AdvisorNotifier extends Notifier<AdvisorState> {
  /// Окремо фільмів і серіалів.
  static const _shown = 30;

  CancelSignal? _cancel;

  @override
  AdvisorState build() {
    // З іншим ключем каталогу запущений підбір уже нічого не дасть.
    ref.watch(tmdbProvider);
    ref.onDispose(() => _cancel?.cancel());
    return const AdvisorState();
  }

  /// Додає або прибирає вже вибране. Шосте не додається.
  void toggle(TmdbTitle title) {
    final picked = state.isPicked(title);
    if (!picked && state.isFull) return;
    state = AdvisorState(
      picks: [
        for (final p in state.picks)
          if (!AdvisorState._same(p, title)) p,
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
      kind: state.kind,
    );
  }

  void setKind(TitleKind? kind) => state = AdvisorState(
    picks: state.picks,
    preferences: state.preferences,
    step: state.step,
    ranking: state.ranking,
    kind: kind,
  );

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
  ) {
    final left = {for (final kind in TitleKind.values) kind: _shown};
    return [
      for (final match in rankFilms(matches, preferences))
        if ((left[match.film.title.kind] = left[match.film.title.kind]! - 1) >=
            0)
          match,
    ];
  }
}

/// Фільми й серіали за назвою. Порожня назва — порожній список.
final advisorSearchProvider = FutureProvider.autoDispose
    .family<List<TmdbTitle>, String>((ref, query) async {
      final tmdb = ref.watch(tmdbProvider);
      if (query.isEmpty || tmdb == null) return const [];
      final cancel = CancelSignal();
      ref.onDispose(cancel.cancel);
      // Доки людина друкує, запиту немає.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (cancel.isCancelled) return const [];
      // Першої сторінки досить: далі йдуть зовсім віддалені назви.
      return tmdb.searchTitles(query, cancel: cancel).first;
    }, retry: (_, _) => null);

/// Відомі фільми й серіали впереміш, з яких легко почати вибір.
final popularFilmsProvider = FutureProvider<List<TmdbTitle>>((ref) async {
  final cancel = CancelSignal();
  ref.onDispose(cancel.cancel);
  final tmdb = ref.watch(tmdbProvider);
  if (tmdb == null) return const [];
  final lists = await Future.wait([
    for (final kind in TitleKind.values)
      tmdb.discoverFilms(kind, const {
        'sort_by': 'vote_count.desc',
      }, cancel: cancel),
  ]);
  return [
    for (var i = 0; lists.any((list) => i < list.length); i++)
      for (final list in lists)
        if (i < list.length) list[i].title,
  ];
}, retry: (_, _) => null);

/// Переглянуте й обране, знайдене в каталозі.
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
  ];
  final found = <(TitleKind, int), TmdbTitle>{};
  for (final group in groups.take(limit)) {
    try {
      final title = await tmdb.findTitle(group, cancel: cancel);
      if (title != null) found[(title.kind, title.id)] = title;
    } on SourceException {
      // Без однієї назви підказка лишається корисною.
    }
  }
  return found.values.toList();
}, retry: (_, _) => null);
