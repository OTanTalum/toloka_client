import 'dart:async';

import '../search/matching.dart';
import '../search/models.dart';
import '../search/title_group.dart';
import '../search/title_parser.dart';
import '../storage/library_store.dart';
import 'release_source.dart';
import 'request_queue.dart';
import 'tmdb.dart';

/// З'ясовує, чи є фільм із каталогу TMDB на трекерах.
class AvailabilityFinder {
  AvailabilityFinder(
    this._store,
    this._sources, {
    Duration gap = const Duration(seconds: 1),
    this.settle = const Duration(milliseconds: 500),
  }) : _queues = {
         for (final source in _sources)
           source.id: RequestQueue(
             (query, cancel) => source
                 .search(SearchQuery(title: query), cancel: cancel)
                 .timeout(
                   source.timeout,
                   onTimeout: () =>
                       throw const SourceException(SourceStatus.timeout),
                 ),
             gap: gap,
           ),
       };

  /// Плитка, яку одразу прогорнули, не має коштувати запиту.
  final Duration settle;

  final LibraryStore _store;
  final List<ReleaseSource> _sources;

  /// Окрема черга кожного сайту: пауза одного не зупиняє іншого.
  final Map<String, RequestQueue<SourcePage>> _queues;

  /// null — фільму немає. [SourceException] — з'ясувати не вдалося.
  Future<TitleGroup?> find(
    TmdbTitle title, {
    required CancelSignal cancel,
  }) async {
    // Анонсоване не шукаємо: на трекерах його ще не може бути.
    final year = title.year;
    if (year == null || year > DateTime.now().year) return null;

    final saved = await _store.availability(title);
    if (saved != null) return _match(saved, title);

    final settled = Completer<void>();
    final timer = Timer(settle, settled.complete);
    await Future.any([settled.future, cancel.whenCancelled]);
    timer.cancel();
    if (cancel.isCancelled) throw const SourceException(SourceStatus.failed);

    SourceException? failure;
    var answered = false;
    for (final source in _sources) {
      try {
        final page = await _queues[source.id]!.get(trackerQuery(title), cancel);
        answered = true;
        final found = _match(page.releases, title);
        if (found != null) {
          // Решту роздач дошукає сторінка фільму.
          await _store.saveAvailability(title, found.releases);
          return found;
        }
        // Потрібна роздача могла лишитися на наступній сторінці.
        if (page.nextCursor != null) {
          failure = const SourceException(SourceStatus.failed);
        }
      } on SourceException catch (e) {
        // Непідключене джерело нічого не каже про наявність.
        if (e.status != SourceStatus.authRequired) failure = e;
      }
    }
    if (failure != null) throw failure;
    if (!answered) throw const SourceException(SourceStatus.authRequired);
    await _store.saveAvailability(title, const []);
    return null;
  }

  /// Забуває відповідь, щоб [find] перевірив трекери знову.
  Future<void> forget(TmdbTitle title) async {
    for (final queue in _queues.values) {
      queue.forget(trackerQuery(title));
    }
    await _store.forgetAvailability(title);
  }

  static TitleGroup? _match(List<Release> releases, TmdbTitle title) =>
      groupReleases(releases.where(isVideo))
          .where((group) => _isSame(group, title))
          .firstOrNull;

  static bool _isSame(TitleGroup group, TmdbTitle title) {
    if (group.kind != title.kind) return false;
    if (!group.names.map(normalName).any(title.names.contains)) return false;
    final year = group.year;
    final expected = title.year;
    if (year == null || expected == null) return group.kind == TitleKind.series;
    // Пізній сезон має свій рік, але перший виходить разом із серіалом.
    final laterSeason =
        group.kind == TitleKind.series && group.seasons?.first != 1;
    return laterSeason ? year >= expected - 1 : (year - expected).abs() <= 1;
  }
}

final _latin = RegExp('[a-zA-Z]');
final _punctuation = RegExp(r"[^\p{L}\p{N}'’]+", unicode: true);

/// Трекери пишуть оригінальну назву латиницею. Розділові знаки заважають
/// збігу: «Dune: Part Two» там буває і без двокрапки.
String trackerQuery(TmdbTitle title) =>
    (_latin.hasMatch(title.original) ? title.original : title.title)
        .replaceAll(_punctuation, ' ')
        .trim();
