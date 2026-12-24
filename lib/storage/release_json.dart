import '../search/models.dart';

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
  titleId: json['titleId'] as String?,
  addedOn: switch (json['addedOn']) {
    final String date => DateTime.parse(date),
    _ => null,
  },
);

Uri? _uri(Object? value) => value is String ? Uri.tryParse(value) : null;
