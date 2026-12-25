import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/advisor/film_advisor.dart';
import 'package:toloka_client/advisor/similarity.dart';
import 'package:toloka_client/sources/release_source.dart';

import 'fake_catalog.dart';

final chosen = [
  for (final id in [1, 2]) catalogTitle(id),
];

void main() {
  test('фільми й серіали без вибраних, короткометражок і ток-шоу', () async {
    final (tmdb, seen) = fakeCatalog();
    final steps = await FilmAdvisor(tmdb)
        .recommend(chosen, cancel: CancelSignal())
        .toList();
    expect(steps.first.matches, isNull);
    expect(steps.first.profile.genres.first, 'Фантастика');
    expect(
      steps.last.matches!.map((m) => m.film.title.title),
      unorderedEquals(['Близький', 'Далекий', 'Середній', 'Станція', 'Кухня']),
    );
    expect(steps.last.compared, steps.last.total);
    // Кожен фільм запитано раз: два вибрані й шість кандидатів.
    final films = seen.where((r) => r.uri.pathSegments.length == 3);
    expect(
      films.where((r) => !r.uri.path.contains('/discover/')),
      hasLength(8),
    );
  });

  test('незавантажений кандидат не зриває підбору', () async {
    final (tmdb, _) = fakeCatalog(broken: {10});
    final last = await FilmAdvisor(tmdb)
        .recommend(chosen, cancel: CancelSignal())
        .last;
    expect(last.matches!.map((m) => m.film.title.id), isNot(contains(10)));
    expect(last.matches, hasLength(4));
  });

  test('за самим серіалом теж є фільми', () async {
    final (tmdb, _) = fakeCatalog();
    final last = await FilmAdvisor(tmdb)
        .recommend([catalogTitle(20)], cancel: CancelSignal())
        .last;
    final ranked = rankFilms(last.matches!, const {});
    expect(ranked.first.film.title.title, 'Близький');
    expect(ranked.map((m) => m.film.title.id), isNot(contains(20)));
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
