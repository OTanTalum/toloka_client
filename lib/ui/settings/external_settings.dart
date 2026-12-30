import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/jackett_source.dart';
import '../../storage/credentials.dart';

final externalProvider = AsyncNotifierProvider<ExternalSettings, ExternalConfig>(
  ExternalSettings.new,
);

class ExternalConfig {
  const ExternalConfig({this.myBit = false, this.uaKino = false, this.yts = false, this.indexes = const {}, this.adultVideo = false, this.noSeeds = false, this.server, this.selected = const {}});
  final Set<String> indexes;
  final bool adultVideo;
  final bool noSeeds;
  final bool myBit;
  final bool yts;
  final bool uaKino;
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
      adultVideo: data['adultVideo'] == true,
      noSeeds: data['noSeeds'] == true,
      uaKino: data['uaKino'] == true,
      indexes: (data['indexes'] as List?)?.whereType<String>().toSet() ?? const {},
      yts: data['yts'] == true,
      myBit: data['myBit'] == true,
      server: data['base'] == null ? null :
          Jackett(jackettBase(data['base'] as String), data['key'] as String),
      selected: Map<String, String>.from(data['selected'] as Map),
    );
  }

  Future<void> save(ExternalConfig value) async {
    await _store.write(value.server == null && !value.myBit && !value.uaKino && !value.yts && value.indexes.isEmpty ? null : jsonEncode({
      'adultVideo': value.adultVideo,
      'noSeeds': value.noSeeds,
      'indexes': value.indexes.toList(),
      'myBit': value.myBit,
      'yts': value.yts,
      'uaKino': value.uaKino,
      'base': value.server?.base.toString(),
      'key': value.server?.key,
      'selected': value.selected,
    }));
    state = AsyncData(value);
  }
}
