import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/release_source.dart';
import '../providers.dart';
import 'home_state.dart';

/// Ряди головної з роздач трекерів. Кожен відкривається окремою сторінкою.
enum LatestSection {
  releases('Останні релізи', showSource: true),
  uhd('Нове в 4K'),
  dub('З українським дубляжем');

  const LatestSection(this.title, {this.showSource = false});

  final String title;

  /// Підписувати, на якому трекері з'явилася роздача.
  final bool showSource;

  bool has(TitleGroup group) => switch (this) {
    releases => true,
    uhd => group.quality == Quality.uhd4k,
    dub => group.ukrainian == Ukrainian.dub,
  };
}

/// Назви трекерів, на яких є роздачі [group].
String? sourceNames(List<ReleaseSource> sources, TitleGroup group) {
  final ids = {for (final r in group.releases) r.source};
  final names = [
    for (final s in sources)
      if (ids.contains(s.id)) s.displayName,
  ];
  return names.isEmpty ? null : names.join(' · ');
}

/// Чи вміє хоч одне джерело віддавати роздачі, старіші за новинки головної.
final hasOlderProvider = Provider(
  (ref) => ref.watch(sourcesProvider).any((s) => s is PagedLatestSource),
);

typedef OlderReleases = ({
  List<Release> releases,

  /// Скільки разів довантажували.
  int pages,
  bool hasMore,
  bool failed,
});

/// Роздачі, старіші за новинки головної. Живуть, доки відкрито сторінку.
final olderReleasesProvider =
    NotifierProvider.autoDispose<OlderReleasesNotifier, OlderReleases>(
      OlderReleasesNotifier.new,
    );

class OlderReleasesNotifier extends Notifier<OlderReleases> {
  late CancelSignal _cancel;
  late List<PagedLatestSource> _sources;

  /// Наступна сторінка джерела. Немає запису — першої ще не питали:
  /// головна могла взяти новинки зі збереженого.
  final _cursors = <String, String>{};
  bool _loading = false;

  @override
  OlderReleases build() {
    _cancel = CancelSignal();
    ref.onDispose(_cancel.cancel);
    _sources = ref
        .watch(sourcesProvider)
        .whereType<PagedLatestSource>()
        .toList();
    _cursors.clear();
    return (
      releases: const [],
      pages: 0,
      hasMore: _sources.isNotEmpty,
      failed: false,
    );
  }

  /// По одній сторінці з кожного джерела. Збій одного не заважає іншим,
  /// його сторінку спитаємо наступного разу.
  Future<void> loadMore() async {
    if (_loading || !state.hasMore) return;
    _loading = true;
    final cancel = _cancel;
    final asked = [..._sources];
    final added = <Release>[];
    var answered = false;
    await Future.wait([
      for (final source in asked)
        _load(source, added, cancel).then((ok) => answered |= ok),
    ]);
    _loading = false;
    if (!ref.mounted || cancel.isCancelled) return;
    added.sort(compareByDate);
    state = (
      releases: [...state.releases, ...added],
      pages: state.pages + 1,
      hasMore: _sources.isNotEmpty,
      failed: !answered && _sources.isNotEmpty,
    );
  }

  Future<bool> _load(
    PagedLatestSource source,
    List<Release> added,
    CancelSignal cancel,
  ) async {
    void take(SourcePage page, {String? after}) {
      if (cancel.isCancelled) return;
      added.addAll(page.releases.where(isVideo));
      // Той самий курсор означав би ту саму сторінку без кінця.
      if (page.nextCursor case final next? when next != after) {
        _cursors[source.id] = next;
      } else {
        _sources.remove(source);
      }
    }

    final request = CancelSignal();
    unawaited(cancel.whenCancelled.then((_) => request.cancel()));
    try {
      if (!_cursors.containsKey(source.id)) {
        take(await source.latest(cancel: request).timeout(source.timeout));
      }
      if (_cursors[source.id] case final cursor?) {
        take(
          await source
              .latestAfter(cursor, cancel: request)
              .timeout(source.timeout),
          after: cursor,
        );
      }
      return true;
    } on TimeoutException {
      request.cancel();
    } on SourceException catch (e) {
      // Без входу повторювати немає сенсу.
      if (e.status == SourceStatus.authRequired) _sources.remove(source);
    } catch (_) {
      // Збій одного джерела не має ховати роздачі інших.
    }
    return false;
  }
}

/// Номери в TMDB, уже відомі головній: із ними різні назви того самого
/// фільму лишаються однією плиткою.
final _knownIdsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(libraryStoreProvider).catalogIds(),
);

/// Новинки головної, а за ними старіші. Показане не стрибає: довантажене
/// стає нижче, а нова роздача того самого фільму — до його плитки.
final allLatestProvider = Provider.autoDispose<List<TitleGroup>>((ref) {
  final latest =
      ref.watch(homeProvider.select((home) => home.value?.latest)) ??
      const <TitleGroup>[];
  final older = ref.watch(olderReleasesProvider.select((o) => o.releases));
  if (older.isEmpty) return latest;
  final ids = ref.watch(_knownIdsProvider).value ?? const {};
  return mergeTitles(
    groupReleases([for (final group in latest) ...group.releases, ...older]),
    (group) => ids[group.key],
  );
});
