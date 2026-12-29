import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/jackett_source.dart';
import '../../storage/credentials.dart';

final externalProvider = AsyncNotifierProvider<ExternalSettings, ExternalConfig>(
  ExternalSettings.new,
);

class ExternalConfig {
  const ExternalConfig({this.myBit = false, this.server, this.selected = const {}});
  final bool myBit;
  final Jackett? server;
  final Map<String, String> selected;
}

class ExternalSettings extends AsyncNotifier<ExternalConfig> {
  static const _store = SecureTokenStore('external_sources_v1');

  @override
  Future<ExternalConfig> build() async {
    final raw = await _store.read();
    if (raw == null) return const ExternalConfig();
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return ExternalConfig(
      myBit: data['myBit'] == true,
      server: data['base'] == null ? null :
          Jackett(jackettBase(data['base'] as String), data['key'] as String),
      selected: Map<String, String>.from(data['selected'] as Map),
    );
  }

  Future<void> save(ExternalConfig value) async {
    await _store.write(value.server == null && !value.myBit ? null : jsonEncode({
      'myBit': value.myBit,
      'base': value.server?.base.toString(),
      'key': value.server?.key,
      'selected': value.selected,
    }));
    state = AsyncData(value);
  }
}
