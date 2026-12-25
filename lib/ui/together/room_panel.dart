import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../together/room_session.dart';
import '../../together/room_view.dart';
import '../common/device.dart';
import '../common/remote_field.dart';
import '../common/theme.dart';
import '../player/player_panel.dart';
import 'player_room.dart';
import 'room_providers.dart';
import 'share.dart';

/// Створює кімнату для відкритого фільму. Текст — чому не вдалося.
typedef RoomStarter = Future<String?> Function();

Future<void> showRoomPanel(
  BuildContext context, {
  required PlayerRoom room,
  required RoomStarter onStart,
}) => showPlayerPanel(context, RoomPanel(room: room, onStart: onStart));

/// Кнопка в плеєрі. Під час спільного перегляду показує, скільки глядачів.
class RoomButton extends ConsumerWidget {
  const RoomButton({super.key, required this.room, required this.onStart});

  final PlayerRoom room;
  final RoomStarter onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final server = ref.watch(roomServerProvider).value;
    return ListenableBuilder(
      listenable: room,
      builder: (context, _) {
        final session = room.session;
        if (session == null && server == null) return const SizedBox.shrink();
        return IconButton(
          tooltip: 'Дивитися разом',
          color: session == null ? Colors.white : AppColors.accent,
          icon: Badge(
            isLabelVisible: session != null,
            label: Text('${session?.view.members.length}'),
            backgroundColor: AppColors.accent,
            textColor: AppColors.background,
            child: Icon(
              session == null ? Icons.group_add_outlined : Icons.group,
            ),
          ),
          onPressed: () => showRoomPanel(context, room: room, onStart: onStart),
        );
      },
    );
  }
}

/// Запрошення і глядачі.
class RoomPanel extends ConsumerStatefulWidget {
  const RoomPanel({super.key, required this.room, required this.onStart});

  final PlayerRoom room;
  final RoomStarter onStart;

  @override
  ConsumerState<RoomPanel> createState() => _RoomPanelState();
}

class _RoomPanelState extends ConsumerState<RoomPanel> {
  final _name = TextEditingController();
  bool _starting = false;
  String? _problem;

  /// Сеанс, для якого зараз поновлюються цифри.
  RoomSession? _invited;

  @override
  void initState() {
    super.initState();
    widget.room.addListener(_follow);
    _follow();
    ref.read(viewerNameProvider.future).then((name) {
      if (mounted && _name.text.isEmpty) _name.text = name;
    });
  }

  @override
  void dispose() {
    widget.room.removeListener(_follow);
    _invited?.inviting = false;
    _name.dispose();
    super.dispose();
  }

  void _follow() {
    final session = widget.room.session;
    if (identical(session, _invited)) return;
    _invited = session;
    session?.inviting = true;
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _problem = null;
    });
    await _saveName();
    final problem = await widget.onStart();
    if (!mounted) return;
    setState(() {
      _starting = false;
      _problem = problem;
    });
  }

  Future<void> _saveName() async {
    await ref.read(viewerNameProvider.notifier).save(_name.text);
    final session = widget.room.session;
    final name = await ref.read(viewerNameProvider.future);
    if (session != null && session.name != name) await session.rename(name);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    left: false,
    child: ListenableBuilder(
      listenable: widget.room,
      builder: (context, _) {
        final session = widget.room.session;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            8,
            24,
            // Екранна клавіатура не має закривати поля імені.
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Дивитися разом',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              ...session == null ? _offer() : _room(context, session),
            ],
          ),
        );
      },
    ),
  );

  Widget _nameField() => RemoteField(
    controller: _name,
    textInputAction: TextInputAction.done,
    onSubmitted: (_) => _saveName(),
    decoration: const InputDecoration(
      labelText: 'Ваше ім’я для інших',
      prefixIcon: Icon(Icons.person_outline),
      fillColor: AppColors.surfaceHigh,
    ),
  );

  List<Widget> _offer() => [
    const Text(
      'Покличте друзів, і фільм ітиме в усіх однаково: та сама хвилина, '
      'спільні пауза й перемотування. Якщо в когось відео зависне, решта '
      'почекає.',
      style: TextStyle(color: AppColors.textSecondary),
    ),
    const SizedBox(height: 24),
    _nameField(),
    const SizedBox(height: 16),
    FilledButton.icon(
      autofocus: true,
      onPressed: _starting ? null : _start,
      icon: const Icon(Icons.group_add),
      label: Text(_starting ? 'Готуємо запрошення…' : 'Покликати друзів'),
    ),
    if (_problem case final problem?)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text('Не вдалося: $problem'),
      ),
    const SizedBox(height: 12),
    const Text(
      'Друзям теж потрібні Кінотолока та власний вхід на трекер.',
      style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
    ),
  ];

  List<Widget> _room(BuildContext context, RoomSession session) {
    final view = session.view;
    final late = view.members.where((m) => !m.ready).length;
    return [
      _Invitation(session: session),
      const SizedBox(height: 16),
      if (!view.playing) ...[
        FilledButton.icon(
          autofocus: true,
          onPressed: () {
            Navigator.pop(context);
            widget.room.follower?.play();
          },
          icon: const Icon(Icons.play_arrow),
          label: Text(late == 0 ? 'Дивитися' : 'Дивитися, коли всі готові'),
        ),
        const SizedBox(height: 16),
      ],
      Text(
        'Глядачі: ${view.members.length}',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: 4),
      for (final member in view.members)
        _MemberRow(
          name: session.nameOf(member),
          member: member,
          me: member.id == view.me,
          playing: view.running,
        ),
      const SizedBox(height: 20),
      _nameField(),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () {
            Navigator.pop(context);
            widget.room.leave();
          },
          icon: const Icon(Icons.logout),
          label: const Text('Далі дивитися без інших'),
        ),
      ),
    ];
  }
}

/// Цифри, а поруч посилання: на телефоні його надсилають, на комп'ютері
/// копіюють, а з телевізора знімають QR-код.
class _Invitation extends ConsumerStatefulWidget {
  const _Invitation({required this.session});

  final RoomSession session;

  @override
  ConsumerState<_Invitation> createState() => _InvitationState();
}

class _InvitationState extends ConsumerState<_Invitation> {
  bool _copied = false;

  Future<void> _send(Uri link) async {
    final title = widget.session.film?.group.name;
    final text = title == null
        ? 'Дивімося разом: $link'
        : 'Дивімося разом «$title»: $link';
    if (await ref.read(textSharerProvider)(text)) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final tv = ref.watch(isTvProvider);
    final server = ref.watch(roomServerProvider).value?.url;
    final link = server == null ? null : widget.session.secret.link(server);
    final code = widget.session.view.code;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: tileRadius,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Цифри для запрошення',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                code == null
                    ? '··· ···'
                    : '${code.substring(0, 3)} ${code.substring(3)}',
                semanticsLabel: code?.split('').join(' '),
                style: const TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const Text(
              'Друг відкриває «Моє», тисне «Приєднатися до перегляду» '
              'й набирає їх.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            if (link != null) ...[
              const SizedBox(height: 14),
              if (tv)
                Row(
                  spacing: 14,
                  children: [
                    QrImageView(
                      data: '$link',
                      size: 112,
                      padding: const EdgeInsets.all(8),
                      backgroundColor: Colors.white,
                      semanticsLabel: 'QR-код запрошення',
                    ),
                    const Expanded(
                      child: Text(
                        'Або зніміть код телефоном і надішліть посилання '
                        'в Telegram чи Viber.',
                      ),
                    ),
                  ],
                )
              else
                FilledButton.icon(
                  onPressed: () => _send(link),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.text,
                    foregroundColor: AppColors.background,
                  ),
                  icon: Icon(_copied ? Icons.check : Icons.send, size: 20),
                  label: Text(
                    _copied ? 'Посилання скопійовано' : 'Надіслати посилання',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.name,
    required this.member,
    required this.me,
    required this.playing,
  });

  final String name;
  final RoomMember member;
  final bool me;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final fine = member.ready && !member.lost;
    final state = fine
        ? (playing ? 'дивиться' : 'готово')
        : describeState(member);
    final progress =
        !member.lost &&
            member.progress > 0 &&
            (member.state == ViewerState.loading ||
                member.state == ViewerState.stalled)
        ? ' · ${member.progress}%'
        : '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        spacing: 12,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: fine ? AppColors.accent : AppColors.surfaceHigh,
            foregroundColor: fine ? AppColors.background : AppColors.text,
            child: Text(
              String.fromCharCode(name.runes.first).toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  me ? '$name (ви)' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '$state$progress',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
