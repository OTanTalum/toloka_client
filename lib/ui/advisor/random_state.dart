import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../advisor/random_film.dart';
import '../../search/models.dart';
import '../../sources/release_source.dart';
import '../home/home_state.dart';
import '../providers.dart';

class RandomState {
  const RandomState({
    this.kind,
    this.mood,
    this.searching = false,
    this.pick,
    this.failure,
  });

  /// null — байдуже.
  final TitleKind? kind;
  final Mood? mood;
  final bool searching;
  final RandomPick? pick;

  /// [SourceStatus.empty] — джерела відповіли, але нічого не підійшло.
  final SourceStatus? failure;
}

/// Живе довше за сторінку, щоб після повернення не випадало те саме.
final randomPickerProvider = Provider(
  (ref) => RandomPicker(
    ref.watch(tmdbProvider),
    ref.watch(availabilityFinderProvider),
  ),
);

final randomProvider =
    NotifierProvider.autoDispose<RandomNotifier, RandomState>(
      RandomNotifier.new,
    );

class RandomNotifier extends Notifier<RandomState> {
  CancelSignal? _cancel;

  @override
  RandomState build() {
    ref.onDispose(() => _cancel?.cancel());
    return const RandomState();
  }

  void setKind(TitleKind? kind) => _reset(kind, state.mood);

  void setMood(Mood? mood) => _reset(state.kind, mood);

  void _reset(TitleKind? kind, Mood? mood) {
    _cancel?.cancel();
    state = RandomState(kind: kind, mood: mood);
  }

  Future<void> roll() async {
    if (state.searching) return;
    final RandomState(:kind, :mood) = state;
    final cancel = _cancel = CancelSignal();
    state = RandomState(kind: kind, mood: mood, searching: true);
    RandomPick? pick;
    SourceStatus? failure;
    try {
      pick = await ref
          .read(randomPickerProvider)
          .pick(
            kind: kind,
            mood: mood,
            latest: ref.read(homeProvider).value?.latest ?? const [],
            cancel: cancel,
          );
      if (pick == null) failure = SourceStatus.empty;
    } on SourceException catch (e) {
      failure = e.status;
    }
    if (cancel.isCancelled) return;
    state = RandomState(kind: kind, mood: mood, pick: pick, failure: failure);
  }
}
