import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/known_searches.dart';
import 'package:toloka_client/search/models.dart';

Release release(String id) =>
    Release(id: id, source: 's', title: 'Дюна', sourceUrl: Uri.https('a.test'));

void main() {
  test('ширший запит відповідає на вужчий, але не навпаки', () {
    final known = KnownSearches()..add('s', 'Дюна', [release('1')]);
    expect(known.find('s', 'дюна'), hasLength(1));
    expect(known.find('s', 'Дюна Частина друга'), hasLength(1));
    expect(known.find('s', 'Дюнами'), isNull);
    expect(known.find('інший', 'Дюна'), isNull);
    known.add('s', 'Чужий Заповіт', const []);
    expect(known.find('s', 'Чужий'), isNull);
  });

  test('забуває за годину та на вимогу', () {
    var now = DateTime(2026);
    final known = KnownSearches(now: () => now)..add('s', 'дюна', const []);
    now = now.add(const Duration(minutes: 59));
    expect(known.find('s', 'дюна'), isEmpty);
    now = now.add(const Duration(minutes: 1));
    expect(known.find('s', 'дюна'), isNull);

    known
      ..add('s', 'дюна', const [])
      ..forget('Дюна Частина друга');
    expect(known.find('s', 'дюна'), isNull);
  });

  test('обрізана сайтом видача й розділові знаки не рахуються', () {
    final known = KnownSearches()
      ..add('s', 'the', [for (var i = 0; i < 201; i++) release('$i')])
      ..add('s', 'дюна: друга', const []);
    expect(known.find('s', 'the'), isNull);
    expect(known.find('s', 'дюна друга'), isNull);
  });
}
