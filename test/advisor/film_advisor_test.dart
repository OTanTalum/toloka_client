import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/advisor/film_advisor.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/tmdb.dart';

import 'fake_catalog.dart';

final chosen = [
  for (final id in [1, 2]) parseTmdbFilm(filmBody(id))!,
];

void main() {
  test('список без вибраних і короткометражок', () async {
    final (tmdb, seen) = fakeCatalog();
    final steps = await FilmAdvisor(tmdb)
        .recommend(chosen, cancel: CancelSignal())
        .toList();
    expect(steps.first.matches, isNull);
    expect(steps.first.profile.genres.first, 'Фантастика');
    expect(
      steps.last.matches!.map((m) => m.film.title.title),
      unorderedEquals(['Близький', 'Далекий', 'Середній']),
    );
    expect(steps.last.compared, steps.last.total);
    // Кожен фільм запитано раз: два вибрані й чотири кандидати.
    final films = seen.where((r) => r.uri.pathSegments.length == 3);
    expect(films.where((r) => r.uri.path.contains('/movie/')), hasLength(6));
  });

  test('незавантажений кандидат не зриває підбору', () async {
    final (tmdb, _) = fakeCatalog(broken: {10});
    final last = await FilmAdvisor(tmdb)
        .recommend(chosen, cancel: CancelSignal())
        .last;
    expect(last.matches!.map((m) => m.film.title.id), isNot(contains(10)));
    expect(last.matches, hasLength(2));
  });

  test('без зв\'язку — збій', () async {
    final (tmdb, _) = fakeCatalog(offline: () => true);
    await expectLater(
      FilmAdvisor(tmdb).recommend(chosen, cancel: CancelSignal()),
      emitsError(isA<SourceException>()),
    );
  });

  test('після скасування запитів немає', () async {
    final (tmdb, seen) = fakeCatalog();
    final cancel = CancelSignal();
    await expectLater(
      FilmAdvisor(tmdb)
          .recommend(chosen, cancel: cancel)
          .map((step) {
            cancel.cancel();
            return step;
          })
          .drain<void>()
          .catchError((Object _) {}, test: (e) => e is SourceException),
      completes,
    );
    expect(seen, hasLength(2));
  });
}
