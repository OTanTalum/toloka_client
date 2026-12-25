import 'package:flutter/material.dart';

import '../../together/room_session.dart';
import '../common/motion.dart';
import '../common/theme.dart';
import 'player_room.dart';

/// Поверх відео: кого чекаємо, що зробили інші й чи є зв'язок.
class RoomOverlay extends StatelessWidget {
  const RoomOverlay({super.key, required this.room, this.remote = false});

  final PlayerRoom room;

  /// На телевізорі кнопку натискають через OK, фокуса вона не бере.
  final bool remote;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: room,
    builder: (context, _) {
      final session = room.session;
      final wait = room.wait;
      final offline = session != null && !session.online;
      final message = offline
          ? 'Немає зв’язку з іншими. Фільм іде далі, а потім стане на спільну '
                'хвилину.'
          : room.message;
      return Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 64, 16, 0),
                  child: AnimatedSwitcher(
                    duration: motion(context, 200),
                    child: message == null
                        ? const SizedBox.shrink()
                        : _Message(message, key: ValueKey(message)),
                  ),
                ),
              ),
            ),
          ),
          if (session != null && wait != null)
            _WaitCard(session: session, wait: wait, room: room, remote: remote),
        ],
      );
    },
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0xE6171B24),
        borderRadius: tileRadius,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );
}

/// Фільм стоїть, доки хтось не наздожене.
class _WaitCard extends StatelessWidget {
  const _WaitCard({
    required this.session,
    required this.wait,
    required this.room,
    required this.remote,
  });

  final RoomSession session;
  final RoomWait wait;
  final PlayerRoom room;
  final bool remote;

  @override
  Widget build(BuildContext context) {
    final others = wait.others;
    final self = session.view.self;
    // Поступ того, хто найдалі від готовності.
    final progress = [
      if (wait.me) self?.progress ?? 0,
      for (final m in others) m.lost ? 0 : m.progress,
    ].fold(100, (a, b) => a < b ? a : b);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        // У маленькому вікні картка інакше не вмістилася б.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 340,
            child: Material(
              color: const Color(0xF2171B24),
              borderRadius: tileRadius,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      wait.me && others.isEmpty
                          ? 'Завантажуємо фільм'
                          : 'Чекаємо, щоб дивитися разом',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    if (wait.me)
                      const Text(
                        'Решта чекає на вас. Далі піде саме.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    for (final member in others.take(3))
                      Text(
                        '${session.nameOf(member)}: ${describeState(member)}',
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    if (others.length > 3)
                      Text(
                        'І ще ${others.length - 3}',
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    const SizedBox(height: 14),
                    LinearProgressIndicator(
                      value: progress == 0 ? null : progress / 100,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                      backgroundColor: AppColors.surfaceHigh,
                    ),
                    if (wait.canSkip) ...[
                      const SizedBox(height: 14),
                      if (remote)
                        const Text(
                          'Натисніть OK, щоб дивитися далі без очікування',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        )
                      else
                        FilledButton(
                          onPressed: room.follower?.play,
                          child: Text(
                            wait.me && others.isEmpty
                                ? 'Хай дивляться без мене'
                                : 'Не чекати',
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
