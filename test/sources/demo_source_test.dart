import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/search_service.dart';
import 'package:toloka_client/sources/demo_source.dart';

void main() {
  test('id фікстур унікальні', () {
    expect(demoReleases.map((r) => r.id).toSet().length, demoReleases.length);
  });

  test('різні варіанти одного фільму лишаються окремими', () async {
    final result = await SearchService([DemoSource()])
        .search(SearchQuery(title: 'дюна', years: (from: 2021, to: 2021)))
        .last;
    expect(result.releases.map((r) => r.id), [
      'dune-4k',
      'dune-1080',
      'dune-unknown-date',
      'dune-720',
    ]);
  });
}
