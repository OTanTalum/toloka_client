import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/subtitle_settings.dart';
import '../torrent/subtitle_tracks.dart';
import 'subtitle_overlay.dart';
import 'subtitle_state.dart';
import 'theme.dart';

/// Налаштування субтитрів. Без [subtitles] — лише вигляд, без доріжок
/// і затримки відкритого відео.
///
/// На широкому екрані панель стоїть збоку, щоб було видно відео.
Future<void> showSubtitlePanel(
  BuildContext context, {
  PlayerSubtitles? subtitles,
}) {
  if (MediaQuery.sizeOf(context).width < TileMetrics.tabletWidth) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      barrierColor: Colors.black26,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.65,
      ),
      builder: (_) => SubtitlePanel(subtitles: subtitles),
    );
  }
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Закрити',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (_, animation, _, child) => SlideTransition(
      position: animation.drive(
        Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOut)),
      ),
      child: child,
    ),
    pageBuilder: (_, _, _) => Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: 380,
        height: double.infinity,
        child: Material(
          color: AppColors.surface,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: SubtitlePanel(subtitles: subtitles),
          ),
        ),
      ),
    ),
  );
}

/// Зміни діють одразу, без кнопки підтвердження.
class SubtitlePanel extends ConsumerStatefulWidget {
  const SubtitlePanel({super.key, this.subtitles});

  final PlayerSubtitles? subtitles;

  @override
  ConsumerState<SubtitlePanel> createState() => _SubtitlePanelState();
}

class _SubtitlePanelState extends ConsumerState<SubtitlePanel> {
  /// У релізах зі стримінгів буває понад 30 мов.
  static const _collapsed = 6;
  static const _loadingText = 'Завантажуємо файли субтитрів із роздачі…';

  bool _allTracks = false;

  void _change(SubtitleSettings Function(SubtitleSettings) edit) =>
      ref.read(subtitleSettingsProvider.notifier).change(edit);

  void _select(SubtitleOption? option) {
    widget.subtitles!.select(option);
    _change((s) => s.withChoice(option?.choice));
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(subtitleSettingsProvider).value ?? const SubtitleSettings();
    final subtitles = widget.subtitles;
    return SafeArea(
      left: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([subtitles]),
        builder: (context, _) {
          final image = subtitles?.selected?.isImage ?? false;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, settings, subtitles),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (subtitles != null) ...[
                        _heading(context, 'Доріжка'),
                        _tracks(subtitles),
                        if (subtitles.loading && subtitles.options.isNotEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(_loadingText),
                          ),
                        if (subtitles.selected != null) ...[
                          _heading(context, 'Затримка'),
                          _DelayRow(subtitles: subtitles),
                        ],
                      ],
                      _heading(context, 'Розмір'),
                      _choices(
                        SubtitleSize.values,
                        settings.size,
                        (v) => v.label,
                        (v) => _change((s) => s.withLook(size: v)),
                        autofocus: subtitles == null,
                      ),
                      _heading(context, 'Висота'),
                      _choices(
                        SubtitleHeight.values,
                        settings.height,
                        (v) => v.label,
                        (v) => _change((s) => s.withLook(height: v)),
                      ),
                      if (image)
                        const Padding(
                          padding: EdgeInsets.only(top: 16),
                          child: Text(
                            'Ця доріжка складається із зображень, тому колір '
                            'і фон змінити не можна.',
                          ),
                        )
                      else ...[
                        _heading(context, 'Колір'),
                        _choices(
                          SubtitleColor.values,
                          settings.color,
                          (v) => v.label,
                          (v) => _change((s) => s.withLook(color: v)),
                        ),
                        _heading(context, 'Фон'),
                        _choices(
                          SubtitleBackground.values,
                          settings.background,
                          (v) => v.label,
                          (v) => _change((s) => s.withLook(background: v)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _header(
    BuildContext context,
    SubtitleSettings settings,
    PlayerSubtitles? subtitles,
  ) {
    final hidden =
        subtitles != null &&
        (subtitles.selected == null || subtitles.selected!.isImage);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Субтитри',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (!settings.hasDefaultLook)
                  TextButton(
                    onPressed: () => _change((s) => s.withDefaultLook()),
                    child: const Text('Скинути'),
                  ),
              ],
            ),
          ),
          // Репліки може не бути на екрані саме зараз, тому вигляд видно тут.
          if (!hidden)
            Container(
              height: 72,
              margin: const EdgeInsets.only(top: 4),
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                borderRadius: tileRadius,
                gradient: LinearGradient(
                  colors: [Color(0xFF3E5C76), Color(0xFFB08968)],
                ),
              ),
              child: SubtitleText(
                'Приклад субтитрів',
                settings: settings,
                fontSize: 18 * settings.size.scale,
              ),
            ),
        ],
      ),
    );
  }

  Widget _tracks(PlayerSubtitles subtitles) {
    if (subtitles.options.isEmpty) {
      return Text(
        subtitles.loading ? _loadingText : 'До цього відео немає субтитрів.',
      );
    }
    bool ukrainian(SubtitleOption o) => languageCode(o.language) == 'uk';
    final sorted = [
      ...subtitles.options.where(ukrainian),
      ...subtitles.options.where((o) => !ukrainian(o)),
    ];
    final selected = subtitles.selected;
    final all = _allTracks || sorted.length <= _collapsed + 1;
    final shown = all
        ? sorted
        : [
            ...sorted.take(_collapsed),
            // Увімкнену доріжку видно завжди.
            ...sorted.skip(_collapsed).where((o) => o == selected),
          ];
    return Wrap(
      spacing: 8,
      children: [
        _chip(
          'Вимкнено',
          selected == null,
          () => _select(null),
          autofocus: selected == null,
        ),
        for (final option in shown)
          _chip(
            option.label,
            option == selected,
            () => _select(option),
            autofocus: option == selected,
          ),
        if (!all)
          ActionChip(
            label: Text('Ще ${sorted.length - shown.length}'),
            onPressed: () => setState(() => _allTracks = true),
          ),
      ],
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  Widget _choices<T>(
    List<T> values,
    T selected,
    String Function(T) label,
    ValueChanged<T> onSelected, {
    bool autofocus = false,
  }) => Wrap(
    spacing: 8,
    children: [
      for (final value in values)
        _chip(
          label(value),
          value == selected,
          () => onSelected(value),
          autofocus: autofocus && value == selected,
        ),
    ],
  );

  Widget _chip(
    String label,
    bool selected,
    VoidCallback onTap, {
    bool autofocus = false,
  }) => ChoiceChip(
    autofocus: autofocus,
    showCheckmark: false,
    label: Text(label),
    labelStyle: selected
        ? const TextStyle(
            color: AppColors.background,
            fontWeight: FontWeight.w700,
          )
        : null,
    selected: selected,
    onSelected: (_) => onTap(),
  );
}

class _DelayRow extends StatelessWidget {
  const _DelayRow({required this.subtitles});

  final PlayerSubtitles subtitles;

  @override
  Widget build(BuildContext context) {
    final delay = subtitles.delay;
    Widget step(String label, int ms) => TextButton(
      style: TextButton.styleFrom(
        backgroundColor: AppColors.surfaceHigh,
        foregroundColor: AppColors.text,
        padding: EdgeInsets.zero,
      ),
      onPressed: () =>
          subtitles.setDelay(subtitles.delay + Duration(milliseconds: ms)),
      child: Text(label),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text(
          delay == Duration.zero
              ? 'Як у файлі'
              : '${formatDelay(delay)} — '
                    '${delay.isNegative ? 'раніше' : 'пізніше'}, ніж у файлі',
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(child: step('−1', -1000)),
            Expanded(child: step('−0,1', -100)),
            Expanded(child: step('+0,1', 100)),
            Expanded(child: step('+1', 1000)),
          ],
        ),
        if (delay != Duration.zero)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => subtitles.setDelay(Duration.zero),
              child: const Text('Прибрати затримку'),
            ),
          ),
      ],
    );
  }
}

String formatDelay(Duration delay) {
  final seconds = (delay.inMilliseconds.abs() / 1000)
      .toStringAsFixed(1)
      .replaceFirst('.', ',');
  return '${delay.isNegative ? '−' : '+'}$seconds с';
}
