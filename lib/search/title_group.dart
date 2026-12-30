import 'matching.dart';
import 'models.dart';
import 'ranking.dart';
import 'title_parser.dart';

/// Один фільм або серіал і всі його роздачі. Самі роздачі лишаються окремими.
class TitleGroup {
  /// Збіги перевірено за тією самою карткою, включно з перекладами.
  factory TitleGroup.details(TitleGroup target, Iterable<Release> items) {
    final all = {for (final r in items) (r.source, r.id): r};
    final rows = all.values.toList()..sort(compareReleases);
    return TitleGroup._(List.unmodifiable(rows), {
      ...target.keys,
      for (final r in rows) 'release:${r.source}:${r.id}',
    });
  }

  TitleGroup._(this.releases, this.keys)
    : names = _namesOf(releases),
      _year = null,
      _kind = null;

  /// Фільм із каталогу, для якого роздач немає або їх ще не знайдено.
  /// Ключі ті самі, які мала б його роздача.
  TitleGroup.unreleased({
    required this.names,
    required int? year,
    required TitleKind kind,
  }) : releases = const [],
       _year = year,
       _kind = kind,
       keys = {
         for (final words in names.map(normalName))
           if (words.isNotEmpty)
             kind == TitleKind.series ? 'series:$words' : 'name:$words|$year',
         'catalog:${kind.name}:${names.first}|$year',
       };

  /// Українська назва зрозуміліша, навіть якщо її роздача не перша.
  static List<String> _namesOf(List<Release> releases) {
    final all = releases.map((r) => parseNames(r.title));
    return all.where((names) => _cyrillic.hasMatch(names.first)).firstOrNull ??
        all.first;
  }

  final int? _year;
  final TitleKind? _kind;

  /// Порожньо лише для [TitleGroup.unreleased]. Порядок — від [compareReleases].
  final List<Release> releases;

  /// Усе, за чим можна впізнати той самий фільм в іншій видачі.
  final Set<String> keys;

  /// Українська назва, далі оригінальна, якщо вони є в заголовку.
  final List<String> names;

  String get key => keys.first;
  String get name => names.first;
  String? get originalName => names.length > 1 ? names.last : null;

  /// Рік серіалу — найраніший: кожен сезон може мати свій.
  int? get year =>
      _year ??
      (kind == TitleKind.series ? _firstSeasonYear : _first((r) => r.year));

  int? get _firstSeasonYear => releases
      .map((r) => r.year)
      .nonNulls
      .fold(null, (first, y) => first == null || y < first ? y : first);

  /// Від першого до останнього сезону, які є в роздачах.
  Seasons? get seasons {
    final numbers = seasonNumbers;
    return numbers.isEmpty ? null : (first: numbers.first, last: numbers.last);
  }

  /// Сезони, для яких є роздачі, за зростанням.
  List<int> get seasonNumbers => {
    for (final r in releases)
      if (r.seasons case final s?)
        for (var n = s.first; n <= s.last; n++) n,
  }.toList()..sort();

  /// Роздачі сезону, зокрема збірки з кількох сезонів.
  List<Release> releasesOf(int season) => [
    for (final r in releases)
      if (r.seasons case final s? when s.first <= season && season <= s.last) r,
  ];

  /// Досить однієї роздачі з ознакою серіалу: решта могла її не вказати.
  TitleKind get kind =>
      _kind ??
      (releases.any((r) => r.kind == TitleKind.series)
          ? TitleKind.series
          : TitleKind.film);

  Quality? get quality => _best((r) => r.quality);
  Ukrainian? get ukrainian => _best((r) => r.ukrainian);

  /// Постер, який джерело віддало разом із роздачею.
  Uri? get previewUrl => _first((r) => r.previewUrl);

  /// Скільки людей роздає найпопулярнішу з роздач. null — невідомо.
  int? get seeders => releases
      .map((r) => r.seeders)
      .nonNulls
      .fold(null, (most, n) => most == null || n > most ? n : most);

  bool hasSeeders(int count) => (seeders ?? 0) >= count;

  bool isSameTitle(TitleGroup other) => keys.any(other.keys.contains);

  T? _first<T extends Object>(T? Function(Release) read) =>
      releases.map(read).nonNulls.firstOrNull;

  T? _best<T extends Enum>(T? Function(Release) read) => releases
      .map(read)
      .nonNulls
      .fold(null, (best, v) => best == null || v.index > best.index ? v : best);
}

final _cyrillic = RegExp('[а-яіїєґ]', caseSensitive: false);

typedef _Draft = ({int order, List<Release> releases, Set<String> keys});

/// Групує роздачі за номером фільму на сайті або за назвою та роком.
/// Без року й номера роздача лишається сама: однакові назви мають і ремейки.
/// Серіал збирається за самою назвою, бо роки сезонів різні.
List<TitleGroup> groupReleases(Iterable<Release> releases) {
  final latest = <(String, String), Release>{};
  for (final r in releases) {
    // Свіжа відповідь сайту не знає номера, який роздачі дав [mergeTitles].
    final known = latest[(r.source, r.id)]?.titleId;
    latest[(r.source, r.id)] = r.titleId == null && known != null
        ? r.withTitleId(known)
        : r;
  }
  final unique = latest.values;
  final idsByName = <String, Set<String>>{};
  for (final release in unique) {
    if (release.titleId case final id?) {
      for (final name in _nameKeys(release)) {
        idsByName.putIfAbsent(name, () => {}).add(id);
      }
    }
  }

  final groups = <_Draft>{};
  final byKey = <String, _Draft>{};
  for (final release in unique) {
    final keys = {
      ?release.titleId,
      // Назва, спільна для різних фільмів, нічого не доводить.
      for (final name in _nameKeys(release))
        if ((idsByName[name]?.length ?? 0) < 2) name,
      'release:${release.source}:${release.id}',
    };
    final same = {for (final key in keys) ?byKey[key]}.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    final target =
        same.firstOrNull ?? (order: byKey.length, releases: [], keys: {});
    groups.add(target);
    for (final other in same.skip(1)) {
      target.releases.addAll(other.releases);
      target.keys.addAll(other.keys);
      groups.remove(other);
    }
    target.releases.add(release);
    target.keys.addAll(keys);
    for (final key in same.length > 1 ? target.keys : keys) {
      byKey[key] = target;
    }
  }
  return [
    for (final g in groups)
      TitleGroup._(
        List.unmodifiable(g.releases..sort(compareReleases)),
        Set.unmodifiable(g.keys),
      ),
  ];
}

/// Об'єднує групи, для яких [identity] дає те саме, наприклад номер у TMDB:
/// один сайт пише «Ягуар», інший «Jaguar». null — невідомо.
///
/// Роздачі отримують спільний номер фільму, тож лишаються разом і після
/// збереження чи нового пошуку. Різним номерам самого сайту віримо більше.
List<TitleGroup> mergeTitles(
  List<TitleGroup> groups,
  Object? Function(TitleGroup) identity,
) {
  final same = <Object, List<TitleGroup>>{};
  for (final group in groups) {
    final id = identity(group);
    if (id != null && group.releases.isNotEmpty) {
      same.putIfAbsent(id, () => []).add(group);
    }
  }
  final merged = <TitleGroup, TitleGroup?>{};
  for (final MapEntry(key: id, value: parts) in same.entries) {
    if (parts.length < 2) continue;
    final releases = [for (final part in parts) ...part.releases];
    final numbers = {for (final r in releases) ?r.titleId};
    if (numbers.length > 1) continue;
    final number = numbers.firstOrNull ?? 'tmdb:$id';
    final whole = groupReleases([
      for (final r in releases) r.withTitleId(number),
    ]);
    merged[parts.first] = whole.single;
    for (final part in parts.skip(1)) {
      merged[part] = null;
    }
  }
  return [
    for (final group in groups)
      if (merged.containsKey(group)) ?merged[group] else group,
  ];
}

Iterable<String> _nameKeys(Release release) sync* {
  final year = release.year;
  for (final name in parseNames(release.title)) {
    final words = normalName(name);
    if (words.isEmpty) continue;
    if (release.kind == TitleKind.series) yield 'series:$words';
    if (year != null) yield 'name:$words|$year';
  }
}

/// Роздача для кнопки «Дивитися»: спершу та, яку справді роздають, далі
/// український звук, якість і менший розмір. У мобільній мережі 4K — в кінці.
Release? bestForWatching(Iterable<Release> releases, {required bool metered}) {
  int availability(Release r) => switch (r.seeders) {
    null => 1,
    0 => 0,
    _ => 2,
  };
  int quality(Release r) => switch (r.quality) {
    null => -1,
    Quality.uhd4k when metered => -2,
    final q => q.index,
  };
  int compare(Release a, Release b) => [
    availability(b).compareTo(availability(a)),
    (b.ukrainian?.index ?? -1).compareTo(a.ukrainian?.index ?? -1),
    quality(b).compareTo(quality(a)),
    (a.sizeBytes ?? 1 << 62).compareTo(b.sizeBytes ?? 1 << 62),
    compareReleases(a, b),
  ].firstWhere((c) => c != 0, orElse: () => 0);

  return (releases.toList()..sort(compare)).firstOrNull;
}

/// По одній роздачі на кожну якість, від найвищої; невідома — остання.
List<Release> bestOfEachQuality(Iterable<Release> releases) => [
  for (final quality in [...Quality.values.reversed, null])
    ?bestForWatching(
      releases.where((r) => r.quality == quality),
      metered: false,
    ),
];
