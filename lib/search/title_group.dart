import 'models.dart';
import 'matching.dart';
import 'ranking.dart';
import 'title_parser.dart';

/// Один фільм або серіал і всі його роздачі. Самі роздачі лишаються окремими.
class TitleGroup {
  TitleGroup._(this.releases, this.keys)
    : names = parseNames(releases.first.title);

  /// Хоча б одна роздача. Порядок — від [compareReleases].
  final List<Release> releases;

  /// Усе, за чим можна впізнати той самий фільм в іншій видачі.
  final Set<String> keys;

  /// Українська назва, далі оригінальна, якщо вони є в заголовку.
  final List<String> names;

  String get key => keys.first;
  String get name => names.first;
  String? get originalName => names.length > 1 ? names.last : null;
  int? get year => _first((r) => r.year);
  Seasons? get seasons => _first((r) => r.seasons);

  /// Досить однієї роздачі з ознакою серіалу: решта могла її не вказати.
  TitleKind get kind => releases.any((r) => r.kind == TitleKind.series)
      ? TitleKind.series
      : TitleKind.film;

  Quality? get quality => _best((r) => r.quality);
  Ukrainian? get ukrainian => _best((r) => r.ukrainian);

  /// Роздача, з якої брати постер.
  Release get posterRelease => releases.firstWhere(
    (r) => r.previewUrl != null,
    orElse: () => releases.first,
  );

  bool isSameTitle(TitleGroup other) => keys.any(other.keys.contains);

  T? _first<T extends Object>(T? Function(Release) read) =>
      releases.map(read).nonNulls.firstOrNull;

  T? _best<T extends Enum>(T? Function(Release) read) => releases
      .map(read)
      .nonNulls
      .fold(null, (best, v) => best == null || v.index > best.index ? v : best);
}

typedef _Draft = ({int order, List<Release> releases, Set<String> keys});

/// Групує роздачі за номером фільму на сайті або за назвою та роком.
/// Без року й номера роздача лишається сама: однакові назви мають і ремейки.
List<TitleGroup> groupReleases(Iterable<Release> releases) {
  final unique = {for (final r in releases) (r.source, r.id): r}.values;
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

Iterable<String> _nameKeys(Release release) sync* {
  final year = release.year;
  if (year == null) return;
  for (final name in parseNames(release.title)) {
    final words = tokenize(name);
    if (words.isNotEmpty) yield 'name:${words.join(' ')}|$year';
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
