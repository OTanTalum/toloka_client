import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../storage/subtitle_settings.dart';
import '../../torrent/subtitle_tracks.dart';
import '../common/motion.dart';
import 'subtitle_state.dart';

/// Вбудований показ субтитрів не вміє змінювати вигляд під час перегляду,
/// а на телефоні робить текст завдрібним, тож його замінює [SubtitleOverlay].
const hiddenSubtitleView = SubtitleViewConfiguration(visible: false);

/// Текст субтитрів поверх відео.
class SubtitleOverlay extends ConsumerWidget {
  const SubtitleOverlay({
    super.key,
    required this.player,
    required this.subtitles,
    this.lift = 0,
  });

  final Player player;
  final PlayerSubtitles subtitles;

  /// Місце внизу, зайняте панеллю керування.
  final double lift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(subtitleSettingsProvider).value ?? const SubtitleSettings();
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: subtitles,
        builder: (context, _) {
          // Після вимкнення плеєр ще тримає останню репліку.
          final selected = subtitles.selected;
          if (selected == null || selected.isImage) {
            return const SizedBox.shrink();
          }
          return StreamBuilder<List<String>>(
            stream: player.stream.subtitle,
            initialData: player.state.subtitle,
            builder: (context, snapshot) => SubtitleFrame(
              text: snapshot.data!.first,
              settings: settings,
              lift: lift,
            ),
          );
        },
      ),
    );
  }
}

/// Розташовує репліку відносно кадру 16:9 посередині екрана: у вертикальному
/// положенні телефона відео займає лише його частину.
class SubtitleFrame extends StatelessWidget {
  const SubtitleFrame({
    super.key,
    required this.text,
    required this.settings,
    this.lift = 0,
  });

  static const _fontFraction = 0.05;
  static const _minFontSize = 14.0;

  final String text;
  final SubtitleSettings settings;
  final double lift;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = constraints.maxHeight;
      final frame = min(height, constraints.maxWidth * 9 / 16);
      final lines = [
        for (final line in text.split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ];
      return AnimatedPadding(
        duration: motion(context, 150),
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          bottom: max(
            lift,
            (height - frame) / 2 + frame * settings.height.fraction,
          ),
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: lines.isEmpty
              ? null
              : SubtitleText(
                  lines.join('\n'),
                  settings: settings,
                  fontSize:
                      max(_minFontSize, frame * _fontFraction) *
                      settings.size.scale,
                ),
        ),
      );
    },
  );
}

/// Репліка у вибраному вигляді. Обведення робить текст видимим і без фону.
class SubtitleText extends StatelessWidget {
  const SubtitleText(
    this.text, {
    super.key,
    required this.settings,
    required this.fontSize,
  });

  final String text;
  final SubtitleSettings settings;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: 'Manrope',
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      height: 1.3,
      decoration: TextDecoration.none,
    );
    Widget layer(TextStyle style) => Text(
      text,
      style: style,
      textAlign: TextAlign.center,
      // Розмір субтитрів має власне налаштування.
      textScaler: TextScaler.noScaling,
    );
    final fill = layer(style.copyWith(color: Color(settings.color.argb)));
    if (settings.background == SubtitleBackground.outline) {
      return Stack(
        children: [
          ExcludeSemantics(
            child: layer(
              style.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = fontSize / 6
                  ..strokeJoin = StrokeJoin.round
                  ..color = Colors.black,
              ),
            ),
          ),
          fill,
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color(settings.background.argb),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: fontSize * 0.4,
          vertical: fontSize * 0.1,
        ),
        child: fill,
      ),
    );
  }
}
