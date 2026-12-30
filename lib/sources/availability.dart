import 'dart:async';

import '../search/known_searches.dart';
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
    this.headStart = const Duration(milliseconds: 700),
    this._known,
    this.enabledSources,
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
             // Кількість роздавачів швидко змінюється.
             maxAge: const Duration(minutes: 10),
           ),
       };

  /// Плитка, яку одразу прогорнули, не має коштувати запиту.
  final Duration settle;

  /// Скільки чекати на один сайт, перш ніж спитати й наступний. Якщо перший
  /// відповів швидко, другий запит не потрібен; якщо він зайнятий, плитки не
  /// стоять у його черзі.
  final Duration headStart;

  /// Додаткові джерела дозволені в кеші плитки, але не в її фонових запитах.
  final Set<String>? enabledSources;

  final LibraryStore _store;
  final List<ReleaseSource> _sources;

  /// Що вже відповіли сайти на звичайний пошук.
  final KnownSearches? _known;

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
    if (saved != null) {
      if (saved.isEmpty) return null;
      final enabled = enabledSources;
      final usable = enabled == null
          ? saved
          : saved.where((r) => enabled.contains(r.source)).toList();
      if (usable.isNotEmpty) return _match(usable, title);
      // Джерело вимкнули. Перевіримо решту замість показу старої роздачі.
    }
    if (await _store.isUnsure(title)) {
      throw const SourceException(SourceStatus.failed);
    }

    final settled = Completer<void>();
    final timer = Timer(settle, settled.complete);
    await Future.any([settled.future, cancel.whenCancelled]);
    timer.cancel();
    if (cancel.isCancelled) throw const SourceException(SourceStatus.failed);

    SourceException? failure;
    var answered = false;
    var unsure = false;
    TitleGroup? match;
    // Скасовує й те, що ще чекає в чергах, коли фільм уже знайдено.
    final done = CancelSignal();
    unawaited(cancel.whenCancelled.then((_) => done.cancel()));

    /// [next] пускає наступний сайт, коли цей нічого не дав на першу назву.
    Future<void> ask(ReleaseSource source, void Function() next) async {
      // Трекер може знати лише одну з назв.
      for (final query in _queries(title)) {
        if (done.isCancelled) return;
        try {
          final known = _known?.find(source.id, query);
          final page = known != null
              ? SourcePage(known)
              : await _queues[source.id]!.get(query, done);
          if (match != null) return;
          answered |= source is! PartialSource;
          match = _match(page.releases, title);
          if (match != null) return done.cancel();
          // Потрібна роздача могла лишитися на наступній сторінці.
          if (page.nextCursor != null) unsure = true;
        } on SourceException catch (e) {
          // Непідключене джерело нічого не каже про наявність.
          if (e.status != SourceStatus.authRequired) failure ??= e;
        }
        next();
      }
    }

    final asked = <Future<void>>[];
    for (final source in _sourcesFor(title)) {
      final next = Completer<void>();
      void start() {
        if (!next.isCompleted) next.complete();
      }

      asked.add(ask(source, start));
      final timer = Timer(headStart, start);
      await Future.any([next.future, done.whenCancelled]);
      timer.cancel();
      if (done.isCancelled) break;
    }
    await Future.any([Future.wait(asked), done.whenCancelled]);
    if (match case final found?) {
      // Решту роздач дошукає сторінка фільму.
      await _store.saveAvailability(title, found.releases);
      return found;
    }
    if (cancel.isCancelled) throw const SourceException(SourceStatus.failed);
    if (failure case final error?) throw error;
    if (!answered) throw const SourceException(SourceStatus.authRequired);
    if (unsure) {
      // Наступна спроба за хвилину дала б ту саму відповідь.
      await _store.saveUnsure(title);
      throw const SourceException(SourceStatus.failed);
    }
    await _store.saveAvailability(title, const []);
    return null;
  }

  /// Плитка перевіряє тільки основні джерела. Її порожня відповідь
  /// не є результатом перевірки додаткових джерел на сторінці фільму.
  Future<TitleGroup?> findOnOpen(
    TmdbTitle title, {
    required Future<TitleGroup?> primary,
    void Function()? onExtraFound,
    required CancelSignal cancel,
  }) async {
    SourceException? failure;
    try {
      final existing = await primary;
      if (existing != null) return existing;
    } on SourceException catch (e) {
      failure = e;
    }
    final year = title.year;
    if (year == null || year > DateTime.now().year) return null;

    Future<TitleGroup?> lookup(ReleaseSource source) async {
      for (final query in {..._queries(title), title.original.trim()}) {
        if (cancel.isCancelled) break;
        if (query.isEmpty) continue;
        try {
          final page = await _queues[source.id]!.get(query, cancel, urgent: true);
          final found = _match(page.releases, title);
          if (found != null) return found;
          if (page.nextCursor != null) {
            failure = const SourceException(SourceStatus.failed);
          }
        } on SourceException catch (e) {
          failure = e;
          break;
        }
      }
      return null;
    }

    final first = Completer<TitleGroup?>();
    final pending = _sourcesFor(title).map((source) async {
      final found = await lookup(source);
      if (found != null && !first.isCompleted) first.complete(found);
    });
    unawaited(Future.wait(pending).then<void>((_) {
      if (first.isCompleted) return;
      if (failure case final error?) {
        first.completeError(error);
      } else {
        first.complete(null);
      }
    }, onError: (Object error, StackTrace stack) {
      if (!first.isCompleted) first.completeError(error, stack);
    }));
    // Записуємо лише переможця, щоб пізні відповіді не змінювали плитку.
    final result = await first.future;
    if (result != null && !cancel.isCancelled) {
      await _store.saveAvailability(title, result.releases);
      if (!cancel.isCancelled) onExtraFound?.call();
    }
    return result;
  }

  /// Роздачі фільму, якщо одну з них зараз роздають щонайменше [minSeeders]
  /// людей; null — таких немає. Збережена відповідь не знає, скільки людей
  /// роздає нині, тож сайти питаються знову, але лише за оригінальною назвою.
  Future<TitleGroup?> findSeeded(
    TmdbTitle title, {
    required int minSeeders,
    required CancelSignal cancel,
  }) async {
    final saved = await _store.availability(title);
    if (saved != null && saved.isEmpty) return null;

    SourceException? failure;
    var answered = false;
    for (final source in _sourcesFor(title)) {
      try {
        final page = await _queues[source.id]!.get(
          trackerQuery(title),
          cancel,
          urgent: true,
        );
        answered |= source is! PartialSource;
        final found = _match(page.releases, title);
        if (found == null || !found.hasSeeders(minSeeders)) continue;
        await _store.saveAvailability(title, found.releases);
        return found;
      } on SourceException catch (e) {
        // Про збій каже джерело, до якого людина увійшла.
        if (failure == null || e.status != SourceStatus.authRequired) {
          failure = e;
        }
      }
    }
    if (!answered) {
      throw failure ?? const SourceException(SourceStatus.authRequired);
    }
    return null;
  }

  /// Забуває відповідь, щоб [find] перевірив трекери знову.
  Future<void> forget(TmdbTitle title) async {
    for (final queue in _queues.values) {
      _queries(title).forEach(queue.forget);
    }
    if (_known case final known?) _queries(title).forEach(known.forget);
    await _store.forgetAvailability(title);
  }

  Iterable<ReleaseSource> _sourcesFor(TmdbTitle title) => _sources.where(
    (s) =>
        s is! PartialSource ||
        (title.year != null && s.mayHave(kind: title.kind, year: title.year!)),
  );

  static Set<String> _queries(TmdbTitle title) => {
    trackerQuery(title),
    _plain(title.title),
  };

  static TitleGroup? _match(List<Release> releases, TmdbTitle title) =>
      groupReleases(releases.where(isVideo))
          .where((group) => _isSame(group, _names(group), title))
          .firstOrNull;
}

Set<String> _names(TitleGroup group) => {...group.names.map(normalName)};

/// [names] — готовий результат [_names]: під час зіставлення двох списків
/// групу порівнюють багато разів.
bool _isSame(TitleGroup group, Set<String> names, TmdbTitle title) {
  if (group.kind != title.kind) return false;
  if (group.releases.any((r) => r.titleId == 'tmdb:${title.kind.name}:${title.id}')) return true;
  if (!names.any(title.names.contains)) return false;
  final year = group.year;
  final expected = title.year;
  if (year == null || expected == null) return group.kind == TitleKind.series;
  // Пізній сезон має свій рік, але перший виходить разом із серіалом.
  final laterSeason =
      group.kind == TitleKind.series && group.seasons?.first != 1;
  return laterSeason ? year >= expected - 1 : (year - expected).abs() <= 1;
}

/// Фільм із каталогу та його роздачі; null — серед знайденого їх немає.
typedef CatalogMatch = ({TmdbTitle title, TitleGroup? group});

/// Знаходить для кожного фільму каталогу його роздачі серед уже знайдених.
/// Групи, яким фільму не знайшлося, потрапляють до `others`.
({List<CatalogMatch> titles, List<TitleGroup> others}) matchCatalog(
  List<TmdbTitle> titles,
  List<TitleGroup> groups,
) {
  int distance(TitleGroup group, TmdbTitle title) =>
      group.year == null || title.year == null
      ? 0
      : (group.year! - title.year!).abs();

  final found = <int, TitleGroup>{};
  final others = <TitleGroup>[];
  for (final group in groups) {
    // Книжка чи саундтрек може мати ту саму назву й рік.
    final names = group.releases.any(isVideo)
        ? _names(group)
        : const <String>{};
    int? best;
    for (final (index, title) in titles.indexed) {
      if (_isSame(group, names, title) &&
          (best == null ||
              distance(group, title) < distance(group, titles[best]))) {
        best = index;
      }
    }
    if (best == null) {
      others.add(group);
      continue;
    }
    final previous = found[best];
    final closer =
        previous == null ||
        distance(group, titles[best]) < distance(previous, titles[best]);
    if (closer) found[best] = group;
    // Друга група того самого фільму не має зникнути.
    if (previous != null) others.add(closer ? previous : group);
  }
  return (
    titles: [
      for (final (index, title) in titles.indexed)
        (title: title, group: found[index]),
    ],
    others: others,
  );
}

/// Додає до [matched] групи, які збіглися з фільмом не назвою, а номером у
/// TMDB: [identify] каже, що це за фільм. null — невідомо.
({List<CatalogMatch> titles, List<TitleGroup> others}) mergeMatches(
  ({List<CatalogMatch> titles, List<TitleGroup> others}) matched,
  TmdbTitle? Function(TitleGroup) identify,
) {
  String key(TmdbTitle title) => '${title.kind.name}:${title.id}';
  final others = <String, List<TitleGroup>>{};
  final ids = <TitleGroup, String>{};
  final listed = {for (final (:title, group: _) in matched.titles) key(title)};
  for (final group in matched.others) {
    if (identify(group) case final title?) {
      ids[group] = key(title);
      others.putIfAbsent(key(title), () => []).add(group);
    }
  }
  final left = {...matched.others};
  final titles = <CatalogMatch>[];
  for (final (:title, :group) in matched.titles) {
    final parts = [?group, ...?others[key(title)]];
    final merged = mergeTitles(parts, (_) => key(title));
    // Якщо сайт дав різні номери, решта лишається окремими плитками.
    if (merged.length == 1) left.removeAll(parts);
    titles.add((
      title: title,
      group: merged.length == 1 ? merged.single : group,
    ));
  }
  return (
    titles: titles,
    others: mergeTitles(
      [...left],
      (group) => listed.contains(ids[group]) ? null : ids[group],
    ),
  );
}

final _latin = RegExp('[a-zA-Z]');
final _punctuation = RegExp(r"[^\p{L}\p{N}'’]+", unicode: true);

/// Трекери пишуть оригінальну назву латиницею. Розділові знаки заважають
/// збігу: «Dune: Part Two» там буває і без двокрапки.
String trackerQuery(TmdbTitle title) =>
    _plain(_latin.hasMatch(title.original) ? title.original : title.title);

String _plain(String name) => name.replaceAll(_punctuation, ' ').trim();
