import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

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

/// Знайдені зображення фільмів. Без жодної адреси — шукали й не знайшли.
@DataClassName('ArtworkRow')
class Artworks extends Table {
  TextColumn get key => text()();
  TextColumn get poster => text().nullable()();
  TextColumn get wide => text().nullable()();

  /// Чи питали TMDB: збірка без ключа могла не знайти зображення.
  BoolColumn get tmdb => boolean()();
  DateTimeColumn get checkedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Налаштування у JSON.
class Preferences extends Table {
  TextColumn get id => text()();
  TextColumn get data => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Favorites,
    WatchPositions,
    RecentQueries,
    CachedLists,
    Artworks,
    Preferences,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(
              name: 'library',
              native: DriftNativeOptions(
                // Типово на Windows це була б тека «Документи».
                databaseDirectory: Platform.isAndroid
                    ? null
                    : getApplicationSupportDirectory,
              ),
            ),
      );

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, _) async {
      if (from < 2) {
        // Кеш постерів за номером роздачі замінила таблиця за фільмом.
        await m.deleteTable('posters');
        await m.createTable(artworks);
      }
      if (from < 3) await m.createTable(preferences);
    },
  );
}
