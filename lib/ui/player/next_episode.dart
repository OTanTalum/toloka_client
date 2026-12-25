import 'package:flutter/material.dart';

import '../../torrent/episodes.dart';
import '../../torrent/torrent_player.dart';
import '../common/motion.dart';
import '../common/theme.dart';

enum NextEpisodeStatus { hidden, offered, loading }

/// Перехід до наступної серії: за пів хвилини до кінця пропонує її,
/// а коли відео закінчилося, вмикає.
class NextEpisode extends ChangeNotifier {
  NextEpisode({required this.onPlay, this.onDecline});

  static const offerBefore = Duration(seconds: 30);

  /// Стільки серій поспіль ідуть самі, далі питаємо, чи хтось дивиться.
  static const maxUnattended = 3;

  final void Function(TorrentVideo video) onPlay;
  final VoidCallback? onDecline;

  TorrentVideo? _video;
  NextEpisodeStatus _status = NextEpisodeStatus.hidden;
  int _seconds = 0;
  int _unattended = 0;
  bool _declined = false;

  NextEpisodeStatus get status => _status;
  bool get offered => _status == NextEpisodeStatus.offered;
  bool get loading => _status == NextEpisodeStatus.loading;
  String get label => switch (_video) {
    final video? => episodeLabel(video.name),
    null => '',
  };

  /// Скільки секунд лишилося до переходу.
  int get seconds => _seconds;

  /// Сама серія вже не ввімкнеться, потрібна відповідь.
  bool get asking => _unattended >= maxUnattended;

  /// Почалося нове відео, після нього йде [video]. null — нічого не йде.
  void prepare(TorrentVideo? video) {
    _video = video;
    _declined = false;
    _show(NextEpisodeStatus.hidden);
  }

  void update(Duration position, Duration duration, double rate) {
    if (_video == null || _declined || loading) return;
    final left = duration - position;
    if (duration == Duration.zero || left > offerBefore) {
      return _show(NextEpisodeStatus.hidden);
    }
    final seconds = (left.inMilliseconds / 1000 / rate).ceil();
    _show(NextEpisodeStatus.offered, seconds < 0 ? 0 : seconds);
  }

  /// Відео закінчилося.
  void finish() {
    if (!offered || asking) return;
    _unattended++;
    _play();
  }

  void playNow() {
    if (!offered) return;
    _unattended = 0;
    _play();
  }

  void decline() {
    if (!_declined) onDecline?.call();
    _unattended = 0;
    _declined = true;
    _show(NextEpisodeStatus.hidden);
  }

  void _play() {
    _show(NextEpisodeStatus.loading);
    onPlay(_video!);
  }

  void _show(NextEpisodeStatus status, [int seconds = 0]) {
    if (status == _status && seconds == _seconds) return;
    _status = status;
    _seconds = seconds;
    notifyListeners();
  }
}

/// Картка наступної серії поверх відео, а під час переходу — очікування.
class NextEpisodeOverlay extends StatelessWidget {
  const NextEpisodeOverlay({
    super.key,
    required this.next,
    this.playFocus,
    this.margin = const EdgeInsets.fromLTRB(16, 16, 16, 104),
  });

  final NextEpisode next;
  final FocusNode? playFocus;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: next,
    builder: (context, _) => switch (next.status) {
      NextEpisodeStatus.hidden => const SizedBox.shrink(),
      NextEpisodeStatus.offered => _card(context),
      NextEpisodeStatus.loading => _loading(),
    },
  );

  Widget _card(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.bottomRight,
      child: Padding(
        padding: margin,
        // Великий текст на низькому екрані інакше не вмістився б.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomRight,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Cascade(
              builder: (_, item) => item(
                0,
                Material(
                  color: AppColors.surface,
                  borderRadius: tileRadius,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          next.asking
                              ? 'Ще дивитеся?'
                              : 'Наступна серія через ${next.seconds} с',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          next.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilledButton.icon(
                              focusNode: playFocus,
                              onPressed: next.playNow,
                              icon: const Icon(Icons.skip_next),
                              label: const Text('Увімкнути'),
                            ),
                            TextButton(
                              onPressed: next.decline,
                              child: const Text('Не вмикати'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _loading() => ColoredBox(
    color: Colors.black,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            const CircularProgressIndicator(),
            Text(
              'Вмикаємо наступну серію\n${next.label}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.text),
            ),
          ],
        ),
      ),
    ),
  );
}
