import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../sources/release_source.dart';
import 'device.dart';
import 'formatting.dart';
import 'home_state.dart';
import 'providers.dart';
import 'release_actions.dart';
import 'search_state.dart';
import 'subtitle_panel.dart';
import 'theme.dart';

/// Налаштування: вхід у всі джерела, яким потрібен акаунт.
class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  static const _maxWidth = 840.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref
        .watch(sourcesProvider)
        .whereType<AccountSource>()
        .toList();
    final edge = TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge;
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      appBar: AppBar(titleSpacing: edge, title: const Text('Налаштування')),
      body: SafeArea(
        child: ListView(
          // Поля вводу на весь широкий екран незручні.
          padding: EdgeInsets.fromLTRB(
            edge - 4,
            12,
            max(edge - 4, width - _maxWidth),
            12,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.all(4),
              child: Text(
                'Акаунти',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(4),
              child: Text(
                'Пароль надсилається лише на сайт джерела й не зберігається. '
                'На пристрої лишається зашифрована сесія.',
              ),
            ),
            if (accounts.isEmpty)
              const Padding(
                padding: EdgeInsets.all(4),
                child: Text('Підключеним джерелам вхід не потрібен.'),
              ),
            for (final source in accounts)
              AccountCard(key: ValueKey(source.id), source: source),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
              child: Text(
                'Перегляд',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: const Icon(Icons.subtitles_outlined),
                title: const Text('Субтитри'),
                subtitle: const Text('Розмір, висота, колір і фон'),
                onTap: () => showSubtitlePanel(context),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
              child: Text(
                'Місце на пристрої',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const _ClearCacheCard(),
            if (ref.watch(tmdbProvider) != null) const _TmdbNotice(),
          ],
        ),
      ),
    );
  }
}

class _ClearCacheCard extends ConsumerStatefulWidget {
  const _ClearCacheCard();

  @override
  ConsumerState<_ClearCacheCard> createState() => _ClearCacheCardState();
}

class _ClearCacheCardState extends ConsumerState<_ClearCacheCard> {
  bool _busy = false;

  Future<void> _clear() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Очистити кеш?'),
        content: const Text(
          'Останнє відео й зображення доведеться завантажити знову. '
          'Акаунти, обране, історія та налаштування залишаться.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Скасувати'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Очистити'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    var cleared = true;
    // Збій однієї частини не має лишати на диску решту.
    for (final clear in [
      ref.read(torrentPlayerProvider).clearCache,
      ref.read(imageCacheCleanerProvider),
      ref.read(libraryStoreProvider).clearCache,
    ]) {
      try {
        await clear();
      } catch (e) {
        debugPrint('Cache: $e');
        cleared = false;
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(cleared ? 'Кеш очищено' : 'Не вдалося очистити весь кеш'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: const Icon(Icons.delete_outline),
      title: const Text('Очистити кеш'),
      subtitle: Text(_busy ? 'Очищуємо…' : 'Останнє відео та зображення'),
      // Вимкнений рядок загубив би фокус пульта.
      onTap: _clear,
    ),
  );
}

/// Без логотипа й цього повідомлення TMDB не дозволяє користуватися
/// каталогом. Кольори та пропорції логотипа змінювати не можна.
class _TmdbNotice extends ConsumerWidget {
  const _TmdbNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text('Про застосунок', style: Theme.of(context).textTheme.titleLarge),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 4),
          child: Image(
            image: AssetImage('assets/images/tmdb.png'),
            width: 140,
            semanticLabel: 'TMDB',
          ),
        ),
        const Text(
          'Описи, жанри, дані про акторів і частина зображень — '
          'з каталогу TMDB.\n'
          'This product uses the TMDB API but is not endorsed or certified '
          'by TMDB.',
        ),
        TextButton(
          onPressed: () => ref.openPage(Uri.https('www.themoviedb.org')),
          child: const Text('themoviedb.org'),
        ),
      ],
    ),
  );
}

class AccountCard extends ConsumerStatefulWidget {
  const AccountCard({super.key, required this.source});

  final AccountSource source;

  @override
  ConsumerState<AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends ConsumerState<AccountCard> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = true;
  bool _signedIn = false;
  String _message = 'перевіряємо…';

  @override
  void initState() {
    super.initState();
    _check(widget.source.verify);
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _check(
    Future<void> Function() action, {
    String? authRequired,
  }) async {
    if (!_busy) setState(() => _busy = true);
    var signedIn = false;
    var message = 'вхід виконано';
    try {
      await action();
      signedIn = true;
    } on SourceException catch (e) {
      message = e.status == SourceStatus.authRequired && authRequired != null
          ? authRequired
          : statusText(e.status);
    } catch (_) {
      message = statusText(SourceStatus.failed);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _signedIn = signedIn;
      _message = message;
    });
  }

  Future<void> _login() async {
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _message = 'введіть логін і пароль');
      return;
    }
    FocusScope.of(context).unfocus();
    await _check(
      () => widget.source.login(username, password),
      authRequired: 'логін або пароль не прийнято',
    );
    if (!mounted) return;
    _password.clear();
    if (!_signedIn) return;
    await ref.read(libraryStoreProvider).clearAvailability();
    if (!mounted) return;
    ref.read(searchProvider.notifier).refresh();
    await ref.read(homeProvider.notifier).refresh();
  }

  Future<void> _logout() async {
    await widget.source.logout();
    await _check(widget.source.verify);
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(
            '${widget.source.displayName}: $_message',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_signedIn)
            OutlinedButton(
              onPressed: _busy ? null : _logout,
              child: const Text('Вийти'),
            )
          else ...[
            TextField(
              controller: _username,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Логін'),
            ),
            TextField(
              controller: _password,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => _busy ? null : _login(),
              decoration: const InputDecoration(labelText: 'Пароль'),
            ),
            FilledButton(
              onPressed: _busy ? null : _login,
              child: const Text('Увійти'),
            ),
          ],
        ],
      ),
    ),
  );
}
