import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/awards.dart';
import 'package:toloka_client/storage/library_store.dart';

import '../ui/pump_app.dart' show memoryDatabase;
import 'fake_http.dart';

String _file(String day, int id) =>
    '{"updated":"$day","events":{"globes":{"2026":[[$id,1,2],[7,0,1,1]]}}}';

void main() {
  const edition = (event: AwardEvent.globes, year: 2026);

  test('фільми, серіали й роки', () {
    final table = AwardsTable.parse(_file('2026-01-01', 5));
    expect(table.years(AwardEvent.globes), [2026]);
    expect(table.years(AwardEvent.emmy), isEmpty);
    expect(table.entries(edition), [
      (kind: TitleKind.film, id: 5, wins: 1, nominations: 2),
      (kind: TitleKind.series, id: 7, wins: 0, nominations: 1),
    ]);
    expect(() => AwardsTable.parse('{}'), throwsFormatException);
  });

  group('оновлення списку', () {
    late LibraryStore store;
    var now = DateTime(2026, 2, 1);
    setUp(() {
      final db = memoryDatabase();
      addTearDown(db.close);
      store = LibraryStore(db);
      now = DateTime(2026, 2, 1);
    });

    Future<(int id, int requests)> load(String body, {int status = 200}) async {
      final (dio, seen) = fakeDio((_) => reply(body, status: status));
      final table = await AwardsFile(
        dio,
        store,
        bundled: () async => _file('2026-01-10', 1),
        now: () => now,
      ).load();
      return (table.entries(edition).first.id, seen.length);
    }

    test('свіжий список зберігається на добу', () async {
      expect(await load(_file('2026-01-20', 2)), (2, 1));
      now = now.add(const Duration(hours: 20));
      expect(await load(_file('2026-01-27', 3)), (2, 0));
      now = now.add(const Duration(hours: 5));
      expect(await load(_file('2026-01-27', 3)), (3, 1));
    });

    test('збій лишає останній відомий список', () async {
      expect(await load('', status: 404), (1, 1));
      expect(await load(_file('2026-01-20', 2)), (2, 1));
      now = now.add(const Duration(days: 2));
      expect(await load('<html>'), (2, 1));
    });

    test('вбудований список новіший за завантажений', () async {
      expect(await load(_file('2025-12-01', 2)), (1, 1));
    });
  });

  test('вбудований список має всі події', () async {
    final table = AwardsTable.parse(
      await File('assets/awards.json').readAsString(),
    );
    for (final event in AwardEvent.values) {
      final years = table.years(event);
      expect(years, isNotEmpty, reason: event.name);
      expect(years, [...years]..sort((a, b) => b.compareTo(a)));
      for (final year in years) {
        final wins = [
          for (final e in table.entries((event: event, year: year))) e.wins,
        ];
        expect(wins, isNotEmpty);
        expect(wins, [...wins]..sort((a, b) => b.compareTo(a)));
      }
    }
    // «Одна битва за іншою» — найкращий фільм Оскара 2026.
    expect(table.entries((event: AwardEvent.oscars, year: 2026)).first, (
      kind: TitleKind.film,
      id: 1054867,
      wins: 6,
      nominations: 13,
    ));
  });
}
