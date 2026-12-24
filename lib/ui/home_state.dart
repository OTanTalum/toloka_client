import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../search/title_group.dart';
import '../sources/release_source.dart';
import 'providers.dart';

/// Новинки для рядів головної.
class HomeState {
  const HomeState({
    this.latest = const [],
    this.failures = const [],
    this.loading = false,
  });

  final List<TitleGroup> latest;

  /// Джерела, які не віддали новинок.
  final List<SourceReport> failures;
  final bool loading;
}

final homeProvider = AsyncNotifierProvider<HomeNotifier, HomeState>(
  HomeNotifier.new,
);

class HomeNotifier extends AsyncNotifier<HomeState> {
  static const _cacheId = 'latest';

  /// Постери Толоки — окремі запити, тому ряди оновлюються нечасто.
  static const _maxAge = Duration(hours: 3);

  @override
  Future<HomeState> build() async {
    final cached = await ref.watch(libraryStoreProvider).cachedList(_cacheId);
    final groups = _group(cached?.releases ?? const []);
    final fresh =
        cached != null && DateTime.now().difference(cached.fetchedAt) < _maxAge;
    if (fresh && groups.isNotEmpty) return HomeState(latest: groups);
    if (groups.isEmpty) return _load(groups);
    // Збережене видно одразу, поки вантажаться новинки.
    unawaited(Future(refresh));
    return HomeState(latest: groups, loading: true);
  }

  Future<void> refresh() async {
    if (!ref.mounted) return;
    final before = state.value?.latest ?? const <TitleGroup>[];
    state = AsyncData(HomeState(latest: before, loading: true));
    final next = await _load(before);
    if (ref.mounted) state = AsyncData(next);
  }

  Future<HomeState> _load(List<TitleGroup> before) async {
    final store = ref.read(libraryStoreProvider);
    final releases = <Release>[];
    final failures = <SourceReport>[];

    Future<void> load(LatestSource source) async {
      final cancel = CancelSignal();
      var status = SourceStatus.failed;
      try {
        final page = await source
            .latest(cancel: cancel)
            .timeout(source.timeout);
        releases.addAll(page.releases.where(_isVideo));
        return;
      } on TimeoutException {
        cancel.cancel();
        status = SourceStatus.timeout;
      } on SourceException catch (e) {
        status = e.status;
      } catch (_) {
        // Збій одного джерела не має ховати новинки інших.
      }
      failures.add(
        SourceReport(
          sourceId: source.id,
          sourceName: source.displayName,
          status: status,
        ),
      );
    }

    await Future.wait(
      ref.read(sourcesProvider).whereType<LatestSource>().map(load),
    );
    if (releases.isEmpty) return HomeState(latest: before, failures: failures);
    releases.sort(
      (a, b) => (b.addedOn ?? DateTime(0)).compareTo(a.addedOn ?? DateTime(0)),
    );
    await store.cacheList(_cacheId, releases);
    return HomeState(latest: _group(releases), failures: failures);
  }

  /// Трекери мають і книжки, музику та ігри, у них немає якості відео.
  static bool _isVideo(Release release) => release.quality != null;

  static List<TitleGroup> _group(List<Release> releases) =>
      groupReleases(releases);
}
