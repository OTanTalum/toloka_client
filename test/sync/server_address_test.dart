import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/sync/server_address.dart';

void main() {
  // Застосунок читає цей файл із main, тож помилка в ньому зачепить усіх.
  test('адреса в config/server.json порожня або придатна', () {
    final config =
        jsonDecode(File('config/server.json').readAsStringSync()) as Map;
    final url = config['url'] as String;
    if (url.isNotEmpty) expect(ServerAddress.parse(url), isNotNull);
  });
}
