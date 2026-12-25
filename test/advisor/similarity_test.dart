import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/advisor/film_traits.dart';
import 'package:toloka_client/advisor/similarity.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/release_source.dart';

import 'fake_catalog.dart';

FilmTraits film(int id) =>
    parseFilmTraits(jsonEncode(filmBody(id)), catalogTitle(id).kind);

void main() {
  final picks = [film(1), film(2)];

  group('дані фільму', () {
    test('настрій відділено від теми, відомі слова перекладено', () {
      final traits = film(1);
      expect(traits.keywords.values, ['космос', 'ocean planet']);
      expect(traits.moods.values, ['антиутопія']);
      expect(traits.directors.values, ['Режисер А']);
      expect(traits.runtime, 120);
    });

    test('автор серіалу замість режисерів серій', () {
      final traits = film(20);
      expect(traits.title.kind, TitleKind.series);
      expect(traits.directors.values, ['Режисер А']);
      expect(traits.keywords.values, ['космос', 'ocean planet']);
      expect(traits.runtime, isNull);
    });

    test('службові слова й враження глядачів відкинуто', () {
      final traits = parseFilmTraits(
        jsonEncode({
          ...filmBody(2),
          'keywords': {
            'keywords': [
              {'id': 179430, 'name': 'aftercreditsstinger'},
              {'id': 242, 'name': 'new york city'},
              {'id': 325800, 'name': 'admiring'},
              {'id': 5, 'name': 'submarine'},
            ],
          },
        }),
        TitleKind.film,
      );
      expect(traits.keywords.values, ['submarine']);
      expect(traits.moods, isEmpty);
    });

    test('незрозуміла відповідь — збій джерела', () {
      for (final body in ['', '[]', '{}']) {
        expect(
          () => parseFilmTraits(body, TitleKind.film),
          throwsA(isA<SourceException>()),
          reason: body,
        );
        expect(
          () => parseFilmList(body, TitleKind.film),
          throwsA(isA<SourceException>()),
        );
      }
    });
  });

  group('порівняння', () {
    List<String> ranked(Preferences preferences) => [
      for (final match in rankFilms(
        compareFilms(picks, [film(11), film(12), film(10)]),
        preferences,
      ))
        match.film.title.title,
    ];

    test('за спаданням схожості', () {
      expect(ranked(const {}), ['Близький', 'Середній', 'Далекий']);
    });

    test('схожість від 0 до 1', () {
      for (final match in compareFilms(picks, [...picks, film(10), film(11)])) {
        for (final MapEntry(key: trait, :value) in match.traits.entries) {
          expect(value, inInclusiveRange(0, 1), reason: '$trait');
        }
        expect(match.score(const {}), inInclusiveRange(0, 1));
      }
    });

    test('причини схожості', () {
      final match = compareFilms(picks, [film(10)]).single;
      expect(match.keywords, ['космос', 'ocean planet']);
      expect(match.genres, ['Фантастика', 'Драма']);
      expect(match.directors, {
        'Режисер А': ['Соляріс'],
      });
    });

    test('байдужа ознака не впливає, важлива впливає більше', () {
      final match = compareFilms(picks, [film(12), film(10)]).first;
      expect(match.traits[Trait.director], 0);
      final usual = match.score(const {});
      expect(
        match.score(const {Trait.director: Importance.none}),
        greaterThan(usual),
      );
      expect(
        match.score(const {Trait.director: Importance.high}),
        lessThan(usual),
      );
      // Коли байдуже все, порядок такий, як без налаштувань.
      expect(
        match.score({for (final t in Trait.values) t: Importance.none}),
        usual,
      );
    });

    test('фільм і серіал: жанри з різних переліків зіставлено', () {
      final match = compareFilms([film(1)], [film(20)]).single;
      expect(match.traits[Trait.genres], 1);
      expect(match.genres, ['Науково фантастичний', 'Драма']);
      expect(match.directors, {
        'Режисер А': ['Соляріс'],
      });
    });

    test('без спільних рис', () {
      final match = compareFilms([film(2)], [film(11)]).single;
      expect(match.traits[Trait.keywords], 0);
      expect(match.traits[Trait.genres], 0);
      expect(match.keywords, isEmpty);
      expect(compareFilms(const [], [film(11)]), isEmpty);
    });
  });

  test('смак: спершу спільне для кількох фільмів', () {
    final profile = TasteProfile(picks);
    expect(profile.genres.first, 'Фантастика');
    expect(profile.keywords, ['космос', 'ocean planet', 'moon base']);
    expect(profile.years, (2002, 2004));
  });
}
