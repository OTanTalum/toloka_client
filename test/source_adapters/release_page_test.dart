import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/sources/release_page.dart';

void main() {
  test('Trusted pages come from the installed adapter', () {
    for (final entry in const {
      'toloka': 'https://toloka.to/t1',
      'utp': 'https://utp.to/torrents/1',
      'mazepa': 'https://www.mazepa.to/viewtopic.php?t=1',
    }.entries) {
      expect(releasePage(source: entry.key, id: '1').toString(), entry.value);
    }
    expect(releasePage(source: 'unconfigured', id: '1'), isNull);
  });
}
