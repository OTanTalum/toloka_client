import 'dart:convert';

import 'package:toloka_client/torrent/subtitle_tracks.dart';

Map<String, Object?> subtitleTrack(
  int id, {
  String? lang,
  String? title,
  String codec = 'subrip',
  bool forced = false,
  bool selected = false,
}) => {
  'type': 'sub',
  'id': id,
  'lang': ?lang,
  'title': ?title,
  'codec': codec,
  'forced': forced,
  'selected': selected,
};

/// Поводиться як mpv: пам'ятає властивості та вибрану доріжку.
class FakeSubtitleEngine implements SubtitleEngine {
  FakeSubtitleEngine(this._tracks);

  final List<Map<String, Object?>> _tracks;
  final properties = <String, String>{};

  String? get selected => _tracks
      .where((t) => t['selected'] == true)
      .map((t) => '${t['id']}')
      .firstOrNull;

  @override
  Future<String> get(String property) async =>
      property == 'track-list' ? jsonEncode(_tracks) : '';

  @override
  Future<void> set(String property, String value) async =>
      properties[property] = value;

  @override
  Future<void> select(String? id) async {
    for (final track in _tracks) {
      track['selected'] = '${track['id']}' == id;
    }
  }
}
