import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/ui/search/web_catalogs.dart';

void main() {
  test('Web catalogs use distinct HTTPS destinations, without an empty search', () {
    expect(WebCatalog.values.map((site) => site.host).toSet(), hasLength(10));
    for (final site in WebCatalog.values) {
      expect(site.home.scheme, 'https');
      expect(site.search('  '), site.home);
      expect(site.home.query, isEmpty);
    }
  });

  test('A title is a single encoded query, including punctuation', () {
    const title = 'Кіно & TV? #1';
    final result = WebCatalog.aniTube.search(title);
    expect(result.host, 'www.google.com');
    expect(result.queryParameters, {'q': 'site:anitube.in.ua $title'});
    expect(result.fragment, isEmpty);
  });
}
