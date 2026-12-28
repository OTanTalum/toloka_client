import '../search/models.dart';
import '../sources/release_source.dart';

/// [Release.torrentUrl] навмисно не зберігається: адреса може містити
/// особистий ключ трекера. Джерело знайде торент за номером роздачі.
Map<String, Object?> releaseToJson(Release r) => {
  'id': r.id,
  'source': r.source,
  'title': r.title,
  'sourceUrl': '${r.sourceUrl}',
  'year': ?r.year,
  if (r.seasons case final s?) 'seasons': [s.first, s.last],
  'kind': r.kind.name,
  'quality': ?r.quality?.name,
  'ukrainian': ?r.ukrainian?.name,
  'sizeBytes': ?r.sizeBytes,
  'seeders': ?r.seeders,
  'previewUrl': ?r.previewUrl?.toString(),
  'titleId': ?r.titleId,
  'addedOn': ?r.addedOn?.toIso8601String(),
};

Release releaseFromJson(Map<String, Object?> json) => Release(
  id: json['id'] as String,
  source: json['source'] as String,
  title: json['title'] as String,
  sourceUrl: Uri.parse(json['sourceUrl'] as String),
  year: json['year'] as int?,
  seasons: switch (json['seasons']) {
    [final int first, final int last] => (first: first, last: last),
    _ => null,
  },
  kind: TitleKind.values.asNameMap()[json['kind']],
  quality: Quality.values.asNameMap()[json['quality']],
  ukrainian: Ukrainian.values.asNameMap()[json['ukrainian']],
  sizeBytes: json['sizeBytes'] as int?,
  seeders: json['seeders'] as int?,
  previewUrl: _uri(json['previewUrl']),
  torrentUrl: _uri(json['torrentUrl']),
  titleId: json['titleId'] as String?,
  addedOn: switch (json['addedOn']) {
    final String date => DateTime.parse(date),
    _ => null,
  },
);

/// Адреса торента, якщо в ній є лише номер, а не ключ.
Uri? keylessTorrent(Uri? url) =>
    url != null &&
        url.isScheme('https') &&
        url.userInfo.isEmpty &&
        url.queryParameters.length == 1 &&
        const {'id', 't'}.contains(url.queryParameters.keys.single) &&
        int.tryParse(url.queryParameters.values.single) != null
    ? url
    : null;

/// Сторінка пошуку. На відміну від обраного, живе годину, тож зберігає й
/// адресу торента без ключа: інакше перегляд коштував би зайвого запиту.
Map<String, Object?> pageToJson(SourcePage page) => {
  'next': ?page.nextCursor,
  'releases': [
    for (final r in page.releases)
      {
        ...releaseToJson(r),
        'torrentUrl': ?keylessTorrent(r.torrentUrl)?.toString(),
      },
  ],
};

SourcePage pageFromJson(Map<String, Object?> json) => SourcePage([
  for (final item in json['releases'] as List)
    releaseFromJson((item as Map).cast()),
], nextCursor: json['next'] as String?);

Uri? _uri(Object? value) => value is String ? Uri.tryParse(value) : null;
