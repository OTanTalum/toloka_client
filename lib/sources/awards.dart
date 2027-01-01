import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../search/models.dart';
import '../storage/library_store.dart';
import 'release_source.dart';
import 'source_http.dart';
import 'tmdb.dart';

/// Кінопремія або фестиваль, як у переліку нагород TMDB.
/// [kind] — null, якщо змагаються і фільми, і серіали.
enum AwardEvent {
  oscars('Оскар', 'Премія Американської кіноакадемії', TitleKind.film),
  cannes('Канни', 'Основний конкурс, Золота пальмова гілка', TitleKind.film),
  globes('Золотий глобус', 'Фільми й серіали', null),
  venice('Венеція', 'Основний конкурс, Золотий лев', TitleKind.film),
  berlin('Берлінале', 'Основний конкурс, Золотий ведмідь', TitleKind.film),
  bafta('BAFTA', 'Премія Британської кіноакадемії', TitleKind.film),
  european(
    'Європейський кіноприз',
    'Премія Європейської кіноакадемії',
    TitleKind.film,
  ),
  cesar('Сезар', 'Національна кінопремія Франції', TitleKind.film),
  emmy('Еммі', 'Головна телевізійна премія США', TitleKind.series);

  const AwardEvent(this.label, this.description, this.kind);
  final String label;
  final String description;
  final TitleKind? kind;

  /// Фестиваль має один конкурс, а премія — багато категорій.
  bool get festival => this == cannes || this == venice || this == berlin;
}

/// Учасник конкурсу: номер у TMDB, скільки має нагород і номінацій разом із
/// ними. На фестивалі [wins] — лише головний приз, а [nominations] — участь
/// в конкурсі та решта призів.
typedef AwardEntry = ({TitleKind kind, int id, int wins, int nominations});

/// Учасник, про якого вже відомо все для плитки.
typedef AwardTitle = ({TmdbTitle title, AwardEntry entry});

typedef AwardEdition = ({AwardEvent event, int year});

/// Учасники всіх подій: подія → рік, від найновішого → учасники, спершу
/// переможці. Формат описано в `tool/awards.py`.
class AwardsTable {
  const AwardsTable._(this._updated, this._events);

  /// Пошкоджений файл передає [FormatException].
  factory AwardsTable.parse(String body) {
    if (jsonDecode(body)
        case {
          'updated': final String updated,
          'events': final Map<String, dynamic> events,
        }
        when events.isNotEmpty) {
      return AwardsTable._(DateTime.parse(updated), {
        for (final MapEntry(key: event, value: years) in events.entries)
          if (years is Map<String, dynamic>)
            event: {
              for (final MapEntry(key: year, value: entries) in years.entries)
                int.parse(year): [
                  if (entries is List)
                    for (final entry in entries) ?_entry(entry),
                ],
            },
      });
    }
    throw const FormatException('Невідомий формат нагород');
  }

  static AwardEntry? _entry(Object? entry) => switch (entry) {
    [final int id, final int wins, final int nominations, ...final rest] => (
      kind: rest.isEmpty ? TitleKind.film : TitleKind.series,
      id: id,
      wins: wins,
      nominations: nominations,
    ),
    _ => null,
  };

  final DateTime _updated;
  final Map<String, Map<int, List<AwardEntry>>> _events;

  List<int> years(AwardEvent event) => [...?_events[event.name]?.keys];

  List<AwardEntry> entries(AwardEdition edition) =>
      _events[edition.event.name]?[edition.year] ?? const [];

  bool isNewerThan(AwardsTable other) => _updated.isAfter(other._updated);
}

/// Список щотижня оновлює `.github/workflows/awards.yml`. Застосунок питає
/// про нього не частіше ніж раз на добу, а без зв'язку показує останній
/// завантажений або вбудований.
class AwardsFile {
  AwardsFile(
    this._dio,
    this._store, {
    required this._bundled,
    this._now = DateTime.now,
  });

  static final _url = Uri.https(
    'raw.githubusercontent.com',
    '/OTanTalum/toloka_client/awards-data/awards.json',
  );
  static const _maxAge = Duration(days: 1);

  /// Людина чекає, а вбудований список уже є.
  static const _patience = Duration(seconds: 6);

  final Dio _dio;
  final LibraryStore _store;
  final Future<String> Function() _bundled;
  final DateTime Function() _now;

  Future<AwardsTable> load() async {
    final bundled = AwardsTable.parse(await _bundled());
    final saved = await _store.awards();
    final now = _now();
    final age = saved == null ? null : now.difference(saved.checkedAt);
    final known = _parse(saved?.body);
    if (known == null || age == null || age.isNegative || age > _maxAge) {
      final body = await _download();
      final fresh = _parse(body);
      if (fresh != null) {
        await _store.saveAwards(body!, now);
        return fresh.isNewerThan(bundled) ? fresh : bundled;
      }
    }
    return known != null && known.isNewerThan(bundled) ? known : bundled;
  }

  static AwardsTable? _parse(String? body) {
    if (body == null) return null;
    try {
      return AwardsTable.parse(body);
    } on FormatException {
      return null;
    }
  }

  Future<String?> _download() async {
    final cancel = CancelSignal();
    try {
      final response = await sourceRequest(
        _dio,
        _url,
        cancel: cancel,
      ).timeout(_patience);
      ensureSuccess(response);
      return responseText(response);
    } on TimeoutException {
      cancel.cancel();
      return null;
    } on SourceException {
      return null;
    }
  }
}

/// Додає до номерів назви й постери. Список росте, доки TMDB відповідає.
/// Фільм, про який TMDB не відповів, пропускається; якщо не відповів про
/// жоден, передає [SourceException].
Stream<List<AwardTitle>> loadAwardTitles(
  List<AwardEntry> entries,
  Tmdb tmdb, {
  required CancelSignal cancel,
}) async* {
  final found = <AwardTitle>[];
  SourceException? failure;
  for (final entry in entries) {
    try {
      final title = await tmdb.titleById(entry.kind, entry.id, cancel: cancel);
      if (title == null) continue;
      found.add((title: title, entry: entry));
      yield List.unmodifiable(found);
    } on SourceException catch (e) {
      failure = e;
    }
    if (cancel.isCancelled) return;
  }
  if (found.isNotEmpty) return;
  if (failure != null) throw failure;
  yield const [];
}
