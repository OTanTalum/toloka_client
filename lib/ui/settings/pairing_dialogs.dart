import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../log.dart';
import '../../sync/pairing.dart';
import '../../sync/server_client.dart';
import '../common/device.dart';
import '../common/remote_field.dart';
import '../library/shared_history.dart';
import '../providers.dart';

const _pollEvery = Duration(seconds: 2);

/// Показує код для нового пристрою.
Future<void> showAddDevice(BuildContext context) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => const _AddDeviceDialog(),
);

/// Питає код зі старого пристрою. [code] — уже відомий, із посилання.
Future<void> showJoinAccount(BuildContext context, {String? code}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _JoinDialog(code: code),
    );

class _AddDeviceDialog extends ConsumerStatefulWidget {
  const _AddDeviceDialog();

  @override
  ConsumerState<_AddDeviceDialog> createState() => _AddDeviceDialogState();
}

class _AddDeviceDialogState extends ConsumerState<_AddDeviceDialog> {
  PairingOffer? _offer;
  PairingClaim? _claim;
  DateTime? _expiresAt;
  Timer? _poll;
  bool _busy = false;
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _create();
  }

  @override
  void dispose() {
    _poll?.cancel();
    if (!_done) _offer?.cancel().ignore();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on ServerException catch (e) {
      _fail(e.problem.text);
    } on Object catch (e) {
      appLog.add('Додавання пристрою', e);
      _fail(ServerProblem.other.text);
    }
  }

  void _fail(String message) {
    _poll?.cancel();
    if (mounted) setState(() => _error = message);
  }

  Future<void> _create() => _guard(() async {
    final client = await ref.read(serverClientProvider.future);
    if (client == null) return _fail(ServerProblem.unreachable.text);
    final offer = await PairingOffer.create(client);
    if (!mounted) return offer.cancel();
    setState(() {
      _offer = offer;
      _expiresAt = DateTime.now().add(offer.lifetime);
    });
    _poll = Timer.periodic(_pollEvery, (_) => _check(offer));
  });

  Future<void> _check(PairingOffer offer) async {
    if (_busy || _claim != null) return;
    if (DateTime.now().isAfter(_expiresAt!)) {
      return _fail('код більше не діє, спробуйте ще раз');
    }
    _busy = true;
    try {
      final claim = await offer.claim();
      if (claim == null || !mounted) return;
      _poll?.cancel();
      setState(() => _claim = claim);
    } on ServerException catch (e) {
      // Коротка втрата зв'язку не скасовує коду.
      if (e.problem == ServerProblem.notFound) {
        _fail('код більше не діє, спробуйте ще раз');
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _answer({required bool accept}) => _guard(() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await (accept ? _offer!.accept(_claim!) : _offer!.refuse(_claim!));
      _done = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (accept) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('«${_claim!.name}» додано')));
      // Новий пристрій має застати тут історію й з'явитися у списку.
      final history = ref.read(sharedHistoryProvider.notifier);
      final container = ProviderScope.containerOf(context, listen: false);
      unawaited(
        history.sync(register: true).then((_) async {
          await Future<void>.delayed(_pollEvery * 2);
          container.invalidate(devicesProvider);
        }),
      );
    }
    Navigator.pop(context);
  });

  @override
  Widget build(BuildContext context) {
    final claim = _claim;
    if (_error == null && claim != null) {
      return AlertDialog(
        // Інакше фокус пульта лишився б на місці «Скасувати».
        key: const ValueKey('claim'),
        title: Text('Додати «${claim.name}»?'),
        content: const Text(
          'Історія перегляду на ваших пристроях і на ньому стане спільною. '
          'Якщо це не ваш пристрій, відмовте.',
        ),
        actions: [
          TextButton(
            onPressed: () => _answer(accept: false),
            child: const Text('Відмовити'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => _answer(accept: true),
            child: const Text('Додати'),
          ),
        ],
      );
    }
    return AlertDialog(
      title: const Text('Додати пристрій'),
      content: SingleChildScrollView(
        child: switch ((_error, _offer)) {
          (final error?, _) => Text('Не вдалося: $error.'),
          (_, final offer?) => _code(context, offer),
          _ => const Center(
            heightFactor: 1,
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          ),
        },
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: Text(_error == null ? 'Скасувати' : 'Закрити'),
        ),
      ],
    );
  }

  Widget _code(BuildContext context, PairingOffer offer) => SizedBox(
    // На широкому екрані QR-код стоїть поруч, бо телевізор низький.
    width: MediaQuery.sizeOf(context).width < 600 ? 250 : 440,
    child: Wrap(
      spacing: 24,
      runSpacing: 16,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 250,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              const Text(
                'На новому пристрої відкрийте «Налаштування» → '
                '«Ввести код» і наберіть:',
              ),
              FittedBox(
                child: Text(
                  '${offer.code.substring(0, 3)} ${offer.code.substring(3)}',
                  semanticsLabel: offer.code.split('').join(' '),
                  style: Theme.of(context).textTheme.displaySmall
                      ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 4),
                ),
              ),
              Text(
                'Код діє ${offer.lifetime.inMinutes} хвилин. '
                'Телефоном можна сканувати камерою.',
              ),
            ],
          ),
        ),
        SizedBox.square(
          dimension: 150,
          child: QrImageView(
            data: '${offer.link}',
            backgroundColor: Colors.white,
            semanticsLabel: 'QR-код',
          ),
        ),
      ],
    ),
  );
}

class _JoinDialog extends ConsumerStatefulWidget {
  const _JoinDialog({this.code});

  final String? code;

  @override
  ConsumerState<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends ConsumerState<_JoinDialog> {
  late final _code = TextEditingController(text: widget.code);
  Timer? _poll;
  bool _asking = false;
  bool _waiting = false;
  String? _error;

  @override
  void dispose() {
    _poll?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _fail(ServerProblem problem) {
    _poll?.cancel();
    if (!mounted) return;
    setState(() {
      _waiting = false;
      _error = switch (problem) {
        ServerProblem.notFound => 'Код неправильний або вже не діє',
        ServerProblem.taken => 'Код уже використано, або вам відмовили',
        _ => 'Не вдалося: ${problem.text}',
      };
    });
  }

  Future<void> _send() async {
    if (_waiting) return;
    final code = _code.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != 6) {
      setState(() => _error = 'У коді має бути 6 цифр');
      return;
    }
    setState(() {
      _waiting = true;
      _error = null;
    });
    try {
      final client = await ref.read(serverClientProvider.future);
      if (client == null) return _fail(ServerProblem.unreachable);
      final name = await ref.read(deviceNameProvider.future);
      final request = await PairingRequest.send(client, code, name);
      if (!mounted) return;
      _poll = Timer.periodic(_pollEvery, (_) => _check(request));
    } on ServerException catch (e) {
      _fail(e.problem);
    } on Object catch (e) {
      appLog.add('Приєднання до пристроїв', e);
      _fail(ServerProblem.other);
    }
  }

  Future<void> _check(PairingRequest request) async {
    if (_asking) return;
    _asking = true;
    try {
      final secret = await request.result();
      if (secret == null || !mounted) return;
      _poll?.cancel();
      await ref.read(sharedHistoryProvider.notifier).join(secret);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Готово, історія тепер спільна')),
      );
      ref.invalidate(devicesProvider);
      Navigator.pop(context);
    } on ServerException catch (e) {
      if (e.problem != ServerProblem.unreachable) _fail(e.problem);
    } on Object catch (e) {
      appLog.add('Приєднання до пристроїв', e);
      _fail(ServerProblem.other);
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      _waiting
          ? 'Підтвердьте на іншому пристрої'
          : widget.code != null
          ? 'Це ваш пристрій?'
          : 'Ввести код',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          Text(
            _waiting
                ? 'Там з’явилося запитання, чи додати цей пристрій. '
                      'Натисніть «Додати».'
                : widget.code != null
                ? 'Цей код прийшов із посилання. Продовжуйте, лише якщо '
                      'щойно відсканували його з власного пристрою. Інакше '
                      'вашу історію побачить той, хто надіслав посилання.'
                : 'На пристрої, де вже є ваша історія, відкрийте '
                      '«Налаштування» → «Додати пристрій». '
                      'Історія цього пристрою додасться до спільної.',
          ),
          if (_waiting)
            const LinearProgressIndicator()
          else
            RemoteField(
              controller: _code,
              autofocus: widget.code == null,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.number,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                labelText: 'Код, 6 цифр',
                errorText: _error,
                errorMaxLines: 2,
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        autofocus: _waiting || widget.code != null,
        onPressed: () => Navigator.pop(context),
        child: const Text('Скасувати'),
      ),
      if (!_waiting)
        FilledButton(onPressed: _send, child: const Text('Підключити')),
    ],
  );
}
