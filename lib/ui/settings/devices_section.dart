import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sync/account_server.dart';
import '../../sync/server_client.dart';
import '../common/focus_cue.dart';
import '../library/shared_history.dart';
import '../providers.dart';
import 'pairing_dialogs.dart';

/// Пристрої з однією історією. Без сервера розділу немає.
class DevicesSection extends ConsumerWidget {
  const DevicesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(serverUrlProvider).value == null) {
      return const SizedBox.shrink();
    }
    // Після обміну сервер уже знає про нові пристрої.
    ref.listen(sharedHistoryProvider, (before, now) {
      if (before?.syncedAt == null && now.syncedAt != null) {
        ref.invalidate(devicesProvider);
      }
    });
    final shared = ref.watch(sharedHistoryProvider);
    final others = [
      for (final device
          in ref.watch(devicesProvider).value ?? const <AccountDevice>[])
        if (!device.own) device,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
          child: Text(
            'Мої пристрої',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(4),
          child: Text(_status(context, shared, others)),
        ),
        for (final device in others) _DeviceCard(device),
        _ActionCard(
          icon: Icons.add_to_queue,
          title: 'Додати пристрій',
          subtitle: 'Показати код, який треба набрати на ньому',
          onTap: () => showAddDevice(context),
        ),
        _ActionCard(
          icon: Icons.dialpad,
          title: 'Ввести код',
          subtitle: 'Якщо код показує інший ваш пристрій',
          onTap: () => showJoinAccount(context),
        ),
      ],
    );
  }

  String _status(
    BuildContext context,
    SharedHistoryState shared,
    List<AccountDevice> others,
  ) {
    if (shared.problem case final problem?) {
      return 'Історія не оновлюється: ${problem.text}.';
    }
    if (shared.detached) {
      return 'Цей пристрій від’єднали, тепер у нього власна історія.';
    }
    if (others.isEmpty) {
      return 'Почніть фільм на одному пристрої, а продовжте на іншому.';
    }
    final time = shared.syncedAt;
    return time == null
        ? 'Історія на них спільна.'
        : 'Історія на них спільна, оновлено о ${_time(context, time)}.';
  }
}

String _time(BuildContext context, DateTime time) => MaterialLocalizations.of(
  context,
).formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: true);

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: FocusFrame(
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        onTap: onTap,
      ),
    ),
  );
}

class _DeviceCard extends ConsumerWidget {
  const _DeviceCard(this.device);

  final AccountDevice device;

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Від’єднати «${device.name}»?'),
        content: const Text(
          'Він більше не отримуватиме нових записів. '
          'Уже збережена на ньому історія лишиться.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Скасувати'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Від’єднати'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final server = await ref.read(accountServerProvider.future);
      await server?.remove(device.id);
      messenger.showSnackBar(
        SnackBar(content: Text('«${device.name}» від’єднано')),
      );
    } on ServerException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Не вдалося від’єднати: ${e.problem.text}')),
      );
    }
    if (context.mounted) ref.invalidate(devicesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _ActionCard(
    icon: Icons.devices,
    title: device.name,
    subtitle: 'Був на зв’язку ${_seen(context)}. Натисніть, щоб від’єднати',
    onTap: () => _remove(context, ref),
  );

  /// Сервер оновлює цей час раз на годину.
  String _seen(BuildContext context) {
    final now = DateTime.now();
    if (now.difference(device.seenAt) < const Duration(hours: 2)) {
      return 'щойно';
    }
    return DateUtils.isSameDay(now, device.seenAt)
        ? 'сьогодні о ${_time(context, device.seenAt)}'
        : MaterialLocalizations.of(context).formatShortDate(device.seenAt);
  }
}
