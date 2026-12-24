import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// Обрані фільми. [data] — роздачі у JSON, щоб показати їх без мережі.
class Favorites extends Table {
  TextColumn get key => text()();
  TextColumn get data => text()();
  DateTimeColumn get addedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Де зупинився перегляд кожного відеофайлу.
class WatchPositions extends Table {
  TextColumn get source => text()();
  TextColumn get releaseId => text()();
  TextColumn get fileName => text()();
  TextColumn get data => text()();
  IntColumn get positionMs => integer()();
  IntColumn get durationMs => integer()();
  DateTimeColumn get watchedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {source, releaseId, fileName};
}

class RecentQueries extends Table {
  TextColumn get query => text()();
  DateTimeColumn get usedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {query};
}

/// Останні вдалі відповіді для рядів головної.
class CachedLists extends Table {
  TextColumn get id => text()();
  TextColumn get data => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Адреси зображень, знайдені окремим запитом.
class Posters extends Table {
  TextColumn get source => text()();
  TextColumn get releaseId => text()();
  TextColumn get url => text()();

  @override
  Set<Column> get primaryKey => {source, releaseId};
}

@DriftDatabase(
  tables: [Favorites, WatchPositions, RecentQueries, CachedLists, Posters],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'library'));

  @override
  int get schemaVersion => 1;
}
