import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sync/history_server.dart';
import '../common/device.dart';
import '../common/remote_field.dart';
import '../library/shared_history.dart';
import '../title/release_actions.dart';

/// Підключення до власного сервера, через який пристрої діляться історією.
class SharedHistoryCard extends ConsumerStatefulWidget {
  const SharedHistoryCard({super.key});

  @override
  ConsumerState<SharedHistoryCard> createState() => _SharedHistoryCardState();
}

class _SharedHistoryCardState extends ConsumerState<SharedHistoryCard> {
  final _address = TextEditingController();
  final _code = TextEditingController();
  final _codeField = GlobalKey<RemoteFieldState>();

  /// «Підключити» або «Відключити», залежно від стану.
  final _button = FocusNode();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _address.dispose();
    _code.dispose();
    _button.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    if (_busy) return;
    final tv = ref.read(isTvProvider);
    // Без фокуса пульт перескочив би до наступної картки.
    if (tv) {
      _button.requestFocus();
    } else {
      FocusScope.of(context).unfocus();
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      message = await action();
    } on Object {
      message = 'не вдалося зберегти підключення';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
    if (!tv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _button.requestFocus();
    });
  }

  Future<void> _connect() => _run(() async {
    final access = ServerAccess.parse(_address.text, _code.text);
    if (access == null) return 'перевірте адресу й код, у коді 20 цифр';
    final problem = await ref
        .read(sharedHistoryProvider.notifier)
        .connect(access);
    if (problem == null) _code.clear();
    return problem?.text;
  });

  Future<void> _disconnect() => _run(() async {
    await ref.read(sharedHistoryProvider.notifier).disconnect();
    return null;
  });

  String _status(SharedHistoryState state) {
    if (_busy) return 'зачекайте…';
    if (_message case final message?) return message;
    if (state.access == null) return 'не підключено';
    if (state.problem case final problem?) return problem.text;
    final time = state.syncedAt;
    return time == null
        ? 'підключено'
        : 'оновлено о ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: true)}';
  }

  @override
  Widget build(BuildContext context) {
    final state =
        ref.watch(sharedHistoryProvider).value ?? const SharedHistoryState();
    final access = state.access;
    // Вимкнена кнопка загубила б фокус пульта.
    final disabled = _busy && !ref.watch(isTvProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              'Сервер: ${_status(state)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_busy) const LinearProgressIndicator(),
            if (access != null) ...[
              Text(
                '${access.url.host}:${access.url.port}\n'
                'Місце перегляду з’являється на всіх пристроях, '
                'підключених до цього сервера.',
              ),
              OutlinedButton(
                focusNode: _button,
                onPressed: disabled ? null : _disconnect,
                child: const Text('Відключити'),
              ),
            ] else ...[
              const Text(
                'Почніть фільм на одному пристрої, а продовжте на іншому. '
                'Для цього потрібен власний сервер.',
              ),
              TextButton(
                onPressed: () => ref.openPage(
                  Uri.https('github.com', '/OTanTalum/kinotoloka-server'),
                ),
                child: const Text('Як запустити сервер'),
              ),
              RemoteField(
                controller: _address,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _codeField.currentState?.edit(),
                decoration: const InputDecoration(
                  labelText: 'Адреса сервера',
                  hintText: '192.168.1.10',
                ),
              ),
              RemoteField(
                key: _codeField,
                controller: _code,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.number,
                onSubmitted: (_) => _connect(),
                decoration: const InputDecoration(labelText: 'Код, 20 цифр'),
              ),
              FilledButton(
                focusNode: _button,
                onPressed: disabled ? null : _connect,
                child: const Text('Підключити'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
