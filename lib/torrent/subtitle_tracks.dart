import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../storage/subtitle_settings.dart';

/// Вбудована у файл доріжка субтитрів.
class SubtitleOption {
  const SubtitleOption({
    required this.id,
    this.title,
    this.language,
    this.codec,
    this.forcedFlag = false,
  });

  static final _forcedTitle = RegExp(
    'forced|форсован|написи|надписи',
    caseSensitive: false,
  );
  static const _imageCodecs = {
    'hdmv_pgs_subtitle',
    'dvd_subtitle',
    'dvb_subtitle',
    'xsub',
  };

  final String id;
  final String? title;
  final String? language;
  final String? codec;
  final bool forcedFlag;

  /// Лише написи в кадрі та іншомовні репліки, а не весь діалог.
  bool get forced => forcedFlag || _forcedTitle.hasMatch(title ?? '');

  /// Субтитри з Blu-ray та DVD — готові картинки, а не текст.
  bool get isImage => _imageCodecs.contains(codec);

  SubtitleChoice get choice => SubtitleChoice(
    language: languageCode(language),
    title: title,
    forced: forced,
  );

  String get label {
    final language = languageName(this.language);
    final title = this.title?.trim();
    final name = [
      ?language,
      if (title != null &&
          title.isNotEmpty &&
          title.toLowerCase() != language?.toLowerCase())
        title,
      if (forcedFlag && !_forcedTitle.hasMatch(title ?? '')) 'форсовані',
    ].join(' · ');
    return name.isEmpty ? 'Доріжка $id' : name;
  }
}

/// Доріжки з властивості mpv `track-list` і номер увімкненої.
({List<SubtitleOption> options, String? selected}) parseSubtitleTracks(
  String trackList,
) {
  final options = <SubtitleOption>[];
  String? selected;
  if (trackList.isEmpty) return (options: options, selected: null);
  for (final track in (jsonDecode(trackList) as List).cast<Map>()) {
    if (track['type'] != 'sub') continue;
    final id = '${track['id']}';
    options.add(
      SubtitleOption(
        id: id,
        title: track['title'] as String?,
        language: track['lang'] as String?,
        codec: track['codec'] as String?,
        forcedFlag: track['forced'] == true,
      ),
    );
    if (track['selected'] == true) selected = id;
  }
  return (options: options, selected: selected);
}

/// Доріжка, найближча до останнього вибору користувача: та сама мова, далі
/// той самий вид (повні чи форсовані) і та сама назва. null — мови немає.
SubtitleOption? matchSubtitles(
  List<SubtitleOption> options,
  SubtitleChoice choice,
) {
  int score(SubtitleOption o) =>
      (o.forced == choice.forced ? 2 : 0) + (o.title == choice.title ? 1 : 0);
  SubtitleOption? best;
  for (final option in options) {
    if (languageCode(option.language) != choice.language) continue;
    if (best == null || score(option) > score(best)) best = option;
  }
  return best;
}

/// Те, що субтитрам потрібно від плеєра.
abstract interface class SubtitleEngine {
  Future<String> get(String property);
  Future<void> set(String property, String value);

  /// null вимикає субтитри.
  Future<void> select(String? id);
}

class MpvSubtitleEngine implements SubtitleEngine {
  const MpvSubtitleEngine(this._player, this._native);

  final Player _player;
  final NativePlayer _native;

  @override
  Future<String> get(String property) => _native.getProperty(property);

  @override
  Future<void> set(String property, String value) =>
      _native.setProperty(property, value);

  @override
  Future<void> select(String? id) => _player.setSubtitleTrack(
    id == null ? SubtitleTrack.no() : SubtitleTrack(id, null, null),
  );
}

/// Субтитри відкритого відео: доріжки, вибрана з них і затримка.
///
/// Текст малює Flutter (`SubtitleOverlay`), а субтитри-зображення — сам mpv,
/// тому його показ вмикається лише для них.
class PlayerSubtitles extends ChangeNotifier {
  PlayerSubtitles(this._engine, {this.onDelayChanged});

  static const maxDelay = Duration(seconds: 60);

  final SubtitleEngine _engine;
  final void Function(Duration delay)? onDelayChanged;

  List<SubtitleOption> _options = const [];
  String? _selected;
  Duration _delay = Duration.zero;
  bool _restored = false;
  bool _disposed = false;

  List<SubtitleOption> get options => _options;
  SubtitleOption? get selected =>
      _options.where((o) => o.id == _selected).firstOrNull;
  Duration get delay => _delay;

  /// Наступний файл у тому самому плеєрі: доріжки інші, а затримка своя.
  Future<void> restart(Duration delay) async {
    _options = const [];
    _selected = null;
    _restored = false;
    _delay = delay;
    notifyListeners();
    await _applyDelay();
  }

  /// Викликається щоразу, коли змінився список доріжок у плеєрі. Уперше
  /// вмикає те, що користувач вибрав минулого разу.
  Future<void> refresh(SubtitleSettings settings) async {
    final tracks = parseSubtitleTracks(await _engine.get('track-list'));
    if (_disposed) return;
    _options = tracks.options;
    _selected = tracks.selected;
    await _showImages();
    if (_disposed) return;
    notifyListeners();
    if (_restored || _options.isEmpty) return;
    _restored = true;
    if (settings.off) return select(null);
    final choice = settings.choice;
    final match = choice == null ? null : matchSubtitles(_options, choice);
    if (match != null && match.id != _selected) await select(match);
  }

  Future<void> select(SubtitleOption? option) async {
    _restored = true;
    _selected = option?.id;
    notifyListeners();
    await _engine.select(option?.id);
    if (!_disposed) await _showImages();
  }

  Future<void> _showImages() =>
      _engine.set('sub-visibility', selected?.isImage ?? false ? 'yes' : 'no');

  /// Додатна затримка показує субтитри пізніше.
  Future<void> setDelay(Duration value) async {
    _delay = value > maxDelay
        ? maxDelay
        : (value < -maxDelay ? -maxDelay : value);
    notifyListeners();
    onDelayChanged?.call(_delay);
    await _applyDelay();
  }

  Future<void> _applyDelay() =>
      _engine.set('sub-delay', '${_delay.inMilliseconds / 1000}');

  /// Розмір і висота для субтитрів-зображень; на текст не впливає.
  Future<void> applyStyle(SubtitleSettings settings) async {
    await _engine.set('sub-scale', '${settings.size.scale}');
    if (_disposed) return;
    await _engine.set('sub-pos', '${settings.height.mpvPosition}');
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
