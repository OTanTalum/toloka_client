import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../log.dart';
import '../../together/room_secret.dart';
import '../../together/room_session.dart';
import '../common/device.dart';
import '../common/motion.dart';
import '../common/remote_field.dart';
import '../common/theme.dart';
import '../player/player_page.dart';
import 'room_providers.dart';

/// Питає 6 цифр або посилання. Із [secret] приєднує одразу; [confirm] спершу
/// перепитує, бо посилання міг надіслати будь-хто, а фільм почне
/// завантажуватися з акаунта людини.
Future<void> showJoinRoom(
  BuildContext context, {
  RoomSecret? secret,
  bool confirm = false,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _JoinRoomDialog(secret: secret, confirm: confirm),
);

class _JoinRoomDialog extends ConsumerStatefulWidget {
  const _JoinRoomDialog({this.secret, required this.confirm});

  final RoomSecret? secret;
  final bool confirm;

  @override
  ConsumerState<_JoinRoomDialog> createState() => _JoinRoomDialogState();
}

class _JoinRoomDialogState extends ConsumerState<_JoinRoomDialog> {
  final _input = TextEditingController();
  bool _joining = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.secret case final secret? when !widget.confirm) {
      _joining = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _join(secret));
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    if (_joining) return;
    final text = _input.text.trim();
    // Людина могла вставити все повідомлення з посиланням.
    if (RoomSecret.fromLink(text) case final secret?) {
      _join(secret);
      return;
    }
    final digits = text.replaceAll(RegExp(r'\s'), '');
    if (!RegExp(r'^\d{6}$').hasMatch(digits)) {
      setState(() => _error = 'Наберіть 6 цифр або вставте посилання');
      return;
    }
    _join(null, digits);
  }

  Future<void> _join(RoomSecret? secret, [String code = '']) async {
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final server = await ref.read(roomServerProvider.future);
      if (server == null) throw const RoomException(RoomProblem.offline);
      final name = await ref.read(viewerNameProvider.future);
      final session = secret == null
          ? await RoomSession.joinByCode(server.call, code: code, name: name)
          : await RoomSession.join(server.call, secret: secret, name: name);
      final film = session.film;
      if (!mounted || film == null) {
        await session.leave();
        session.dispose();
        return _fail('оновіть Кінотолоку, щоб дивитися цей фільм');
      }
      ref.read(leftRoomProvider.notifier).remember(null);
      final navigator = Navigator.of(context);
      final route = fadeRoute(
        context,
        PlayerPage(
          group: film.group,
          release: film.release,
          fileName: film.fileName,
          room: session,
        ),
      );
      // Відкритий плеєр має закритися: торент-рушій один на всіх.
      navigator
        ..popUntil((route) => route.isFirst)
        ..push(route).ignore();
    } on RoomException catch (e) {
      _fail(e.problem.text);
    } on Object catch (e, stack) {
      appLog.add('Спільний перегляд', e, stack);
      _fail(RoomProblem.other.text);
    }
  }

  void _fail(String problem) {
    if (!mounted) return;
    setState(() {
      _joining = false;
      _error = 'Не вдалося: $problem';
    });
  }

  @override
  Widget build(BuildContext context) {
    final byLink = widget.secret != null;
    return AlertDialog(
      title: Text(_joining ? 'Приєднуємося…' : 'Приєднатися до перегляду'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              if (_joining)
                const LinearProgressIndicator()
              else if (byLink)
                Text(
                  _error ??
                      'Вас кличуть дивитися фільм разом. Він відкриється '
                          'й почне завантажуватися, інші побачать ваше ім’я.',
                )
              else ...[
                Text(
                  ref.watch(isTvProvider)
                      ? 'Попросіть того, хто вас кличе, назвати 6 цифр: він '
                            'бачить їх у плеєрі, кнопка «Дивитися разом».'
                      : 'Наберіть 6 цифр, які назвав друг, або вставте '
                            'надіслане посилання.',
                ),
                RemoteField(
                  controller: _input,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  // Цифрова клавіатура, з якої можна вставити й посилання.
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    labelText: ref.watch(isTvProvider)
                        ? '6 цифр'
                        : '6 цифр або посилання',
                    errorText: _error,
                    errorMaxLines: 3,
                    suffixIcon: ref.watch(isTvProvider)
                        ? null
                        : IconButton(
                            tooltip: 'Вставити',
                            icon: const Icon(Icons.content_paste),
                            onPressed: _paste,
                          ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          autofocus: _joining || byLink,
          onPressed: () => Navigator.pop(context),
          child: const Text('Скасувати'),
        ),
        if (!_joining)
          FilledButton(
            onPressed: byLink ? () => _join(widget.secret) : _submit,
            child: Text(
              byLink && _error != null ? 'Спробувати ще' : 'Приєднатися',
            ),
          ),
      ],
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || data?.text == null) return;
    _input.text = data!.text!.trim();
    _submit();
  }
}

/// Вхід до чужого перегляду й повернення до щойно закритого. Без сервера
/// нічого не показує.
class JoinRoomCard extends ConsumerWidget {
  const JoinRoomCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(roomServerProvider).value == null) {
      return const SizedBox.shrink();
    }
    final left = ref.watch(leftRoomProvider);
    final edge = TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          if (left != null)
            FilledButton.icon(
              onPressed: () => showJoinRoom(context, secret: left.secret),
              icon: const Icon(Icons.group),
              label: Text(
                'Повернутися до «${left.title}»',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.surfaceHigh,
              foregroundColor: AppColors.text,
            ),
            onPressed: () => showJoinRoom(context),
            icon: const Icon(Icons.group_add_outlined),
            label: const Text('Приєднатися до перегляду'),
          ),
        ],
      ),
    );
  }
}
