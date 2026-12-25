import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../log.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../providers.dart';

/// Журнал помилок, від найновішої. Дотик копіює один запис.
class LogPage extends ConsumerStatefulWidget {
  const LogPage({super.key});

  @override
  ConsumerState<LogPage> createState() => _LogPageState();
}

class _LogPageState extends ConsumerState<LogPage> {
  late List<String> _entries = appLog.entries;

  Future<void> _copy(Iterable<String> entries) async {
    final version = ref.read(appVersionProvider).value;
    await Clipboard.setData(
      ClipboardData(
        text: [
          'TolokaClient ${version ?? ''}, ${Platform.operatingSystem} '
              '${Platform.operatingSystemVersion}',
          ...entries,
        ].join('\n\n'),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Скопійовано')));
  }

  void _clear() {
    appLog.clear();
    setState(() => _entries = appLog.entries);
  }

  @override
  Widget build(BuildContext context) {
    // Версія має бути готова до копіювання.
    ref.watch(appVersionProvider);
    final tv = ref.watch(isTvProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Журнал помилок'),
        actions: [
          if (_entries.isNotEmpty) ...[
            IconButton(
              tooltip: 'Копіювати все',
              onPressed: () => _copy(_entries),
              icon: const Icon(Icons.copy),
            ),
            IconButton(
              tooltip: 'Очистити журнал',
              onPressed: _clear,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: _entries.isEmpty
            ? const Center(child: Text('Помилок не було'))
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: _entries.length,
                itemBuilder: (context, index) => FocusFrame(
                  child: ListTile(
                    autofocus: tv && index == 0,
                    title: Text(
                      _entries[index],
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    onTap: () => _copy([_entries[index]]),
                  ),
                ),
              ),
      ),
    );
  }
}
