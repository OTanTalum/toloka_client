import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Only the module entry point may import concrete adapters', () {
    final imports = RegExp(r'''^\s*(?:import|export|part)\s+[^;]*source_adapters/''',
        multiLine: true);
    final consumers = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true, followLinks: false)) {
      final path = entity.path.replaceAll('\\', '/');
      if (entity is! File || !path.endsWith('.dart') ||
          path.startsWith('lib/source_adapters/')) {
        continue;
      }
      if (imports.hasMatch(entity.readAsStringSync())) consumers.add(path);
    }
    expect(consumers, ['lib/sources/installed_module.dart']);
  });
}
