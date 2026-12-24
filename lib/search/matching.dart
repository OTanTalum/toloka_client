import 'models.dart';

final _apostrophes = RegExp("['’ʼ`]");
final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

List<String> tokenize(String text) => text
    .toLowerCase()
    .replaceAll(_apostrophes, '')
    .split(_separators)
    .where((t) => t.isNotEmpty)
    .toList();

/// Назва без регістру й розділових знаків, для порівняння.
String normalName(String name) => tokenize(name).join(' ');

/// Кожне слово запиту має бути в назві або збігатися з роком.
/// Останнє слово може бути початком слова з назви.
bool matchesTitle(Release release, String queryTitle) {
  final wanted = tokenize(queryTitle);
  if (wanted.isEmpty) return false;
  final available = {
    ...tokenize(release.title),
    if (release.year != null) '${release.year}',
  };
  return wanted.take(wanted.length - 1).every(available.contains) &&
      available.any((t) => t.startsWith(wanted.last));
}

/// Фільтри, спільні для всіх джерел. Збіг за назвою перевіряє саме джерело:
/// воно може знати альтернативні назви, яких немає в заголовку.
/// Невідоме значення не проходить активний фільтр за цим полем.
bool passesFilters(Release release, SearchQuery query) {
  final from = query.addedFrom;
  final addedOn = release.addedOn;
  final season = query.season;
  final seasons = release.seasons;
  return (query.year == null || release.year == query.year) &&
      (season == null ||
          (seasons != null &&
              seasons.first <= season &&
              season <= seasons.last)) &&
      (query.qualities.isEmpty || query.qualities.contains(release.quality)) &&
      (!query.ukrainianAudio ||
          release.ukrainian == Ukrainian.audio ||
          release.ukrainian == Ukrainian.dub) &&
      (from == null || (addedOn != null && !addedOn.isBefore(from)));
}
