import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../log.dart';
import '../../search/models.dart';
import '../../sources/release_source.dart';
import '../../update/updater.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../common/formatting.dart';
import '../common/motion.dart';
import '../common/remote_field.dart';
import '../common/theme.dart';
import '../home/home_page.dart';
import '../home/home_state.dart';
import '../player/subtitle_panel.dart';
import '../providers.dart';
import '../search/search_state.dart';
import '../title/release_actions.dart';
import 'devices_section.dart';
import '../../sources/installed_module.dart';
import 'log_page.dart';

/// Налаштування: вхід у всі джерела, яким потрібен акаунт.
class AccountsPage extends ConsumerStatefulWidget {
  const AccountsPage({super.key});

  @override
  ConsumerState<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends ConsumerState<AccountsPage> {
  static const _maxWidth = 840.0;

  final _content = FocusNode(canRequestFocus: false, skipTraversal: true);
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _focusFirst();
  }

  @override
  void dispose() {
    _content.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Інакше з меню фокус потрапляє на найближче за висотою поле — «Пароль».
  void _focusFirst() {
    if (!ref.read(isTvProvider)) return;
    // Чекає, доки меню саме пересуне фокус.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        if (!mounted) return;
        _scroll.jumpTo(0);
        final nodes = _content.traversalDescendants;
        if (nodes.isEmpty) return;
        // Порядок вузлів не збігається з порядком на екрані.
        nodes.reduce((a, b) => b.rect.top < a.rect.top ? b : a).requestFocus();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(homeTabProvider, (_, tab) {
      if (tab == HomeTab.settings) _focusFirst();
    });
    final accounts = ref
        .watch(sourcesProvider)
        .whereType<AccountSource>()
        .toList();
    final edge = TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge;
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      appBar: AppBar(titleSpacing: edge, title: const Text('Налаштування')),
      body: SafeArea(
        child: Focus(
          focusNode: _content,
          child: ListView(
            controller: _scroll,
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
              const DevicesSection(),
              installedModule.settings(),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
                child: Text(
                  'Перегляд',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Card(
                clipBehavior: Clip.antiAlias,
                child: FocusFrame(
                  child: ListTile(
                    leading: const Icon(Icons.subtitles_outlined),
                    title: const Text('Субтитри'),
                    subtitle: const Text('Розмір, висота, колір і фон'),
                    onTap: () => showSubtitlePanel(context),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
                child: Text(
                  'Місце на пристрої',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const _VideoLimitCard(),
              const _ClearCacheCard(),
              if (ref.watch(updaterProvider) case final updater?) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
                  child: Text(
                    'Оновлення',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                _UpdateCard(updater: updater),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
                child: Text(
                  'Допомога',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Card(
                clipBehavior: Clip.antiAlias,
                child: FocusFrame(
                  child: ListTile(
                    leading: const Icon(Icons.bug_report_outlined),
                    title: const Text('Журнал помилок'),
                    subtitle: const Text(
                      'Лишається на пристрої, його можна скопіювати',
                    ),
                    onTap: () =>
                        Navigator.of(context)
                            .push<void>(fadeRoute(context, const LogPage())),
                  ),
                ),
              ),
              Card(
                clipBehavior: Clip.antiAlias,
                child: FocusFrame(
                  child: ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: const Text('Ліцензії'),
                    subtitle: const Text('Кінотолока вільна, за GPL-3.0'),
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: 'Кінотолока',
                    ),
                  ),
                ),
              ),
              if (ref.watch(tmdbProvider) != null) const _TmdbNotice(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Скільки місця може зайняти фільм, поки його дивляться й після того.
class _VideoLimitCard extends ConsumerWidget {
  const _VideoLimitCard();

  static const _gigabyte = 1024 * 1024 * 1024;

  /// Більше, ніж має будь-який диск.
  static const _unlimited = 1 << 50;

  static String _label(int bytes) =>
      bytes == _unlimited ? 'Без обмежень' : 'До ${bytes ~/ _gigabyte} ГБ';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = ref.watch(isDesktopProvider);
    final options = desktop
        ? const [10 * _gigabyte, 20 * _gigabyte, 50 * _gigabyte, _unlimited]
        : const [2 * _gigabyte, 5 * _gigabyte, 10 * _gigabyte];
    final selected =
        ref.watch(videoLimitProvider).value ??
        (desktop ? _unlimited : options.first);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: FocusFrame(
        child: ListTile(
          leading: const Icon(Icons.sd_storage_outlined),
          title: const Text('Місце для відео'),
          subtitle: Text(_label(selected)),
          onTap: () async {
            final notifier = ref.read(videoLimitProvider.notifier);
            final chosen = await showDialog<int>(
              context: context,
              builder: (context) => SimpleDialog(
                title: const Text('Місце для відео'),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
                    child: Text(
                      'Менший фільм качається цілком і лишається на '
                      'пристрої, доки не ввімкнете інший. Більший качається '
                      'частинами й після перегляду зникає. Діє з наступного '
                      'фільму.',
                    ),
                  ),
                  for (final bytes in options)
                    FocusFrame(
                      child: ListTile(
                        autofocus: bytes == selected,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 24,
                        ),
                        title: Text(_label(bytes)),
                        trailing: bytes == selected
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(context, bytes),
                      ),
                    ),
                ],
              ),
            );
            if (chosen != null) await notifier.select(chosen);
          },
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
      ref.read(torrentFilesProvider).clear,
      ref.read(imageCacheCleanerProvider),
      ref.read(libraryStoreProvider).clearCache,
      ?ref.read(updaterProvider)?.clear,
    ]) {
      try {
        await clear();
      } catch (e) {
        appLog.add('Кеш', e);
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
    child: FocusFrame(
      child: ListTile(
        leading: const Icon(Icons.delete_outline),
        title: const Text('Очистити кеш'),
        subtitle: Text(_busy ? 'Очищуємо…' : 'Останнє відео та зображення'),
        // Вимкнений рядок загубив би фокус пульта.
        onTap: _clear,
      ),
    ),
  );
}

class _UpdateCard extends ConsumerStatefulWidget {
  const _UpdateCard({required this.updater});

  final Updater updater;

  @override
  ConsumerState<_UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends ConsumerState<_UpdateCard> {
  bool _busy = false;
  double? _progress;
  String? _message;

  /// Поки файл качався, користувач міг увімкнути фільм або згорнути застосунок.
  bool get _onScreen =>
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      !const {
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      }.contains(WidgetsBinding.instance.lifecycleState);

  Future<void> _update() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = 'Перевіряємо…';
    });
    String message;
    try {
      message = await _run();
    } on SourceException catch (e) {
      message = 'Не вдалося оновити: ${statusText(e.status)}';
    } catch (e) {
      appLog.add('Оновлення', e);
      message = 'Не вдалося оновити';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = null;
      _message = message;
    });
  }

  Future<String> _run() async {
    final updater = widget.updater;
    final current = await ref.read(appVersionProvider.future);
    final update = await updater.check(current);
    if (update == null) return 'Версія $current найновіша';
    if (mounted) {
      setState(() => _message = 'Завантажуємо версію ${update.version}…');
    }
    final file = await updater.download(
      update,
      onProgress: (progress) {
        // Кожен відсоток, а не кожен отриманий шматок.
        final rounded = (progress * 100).floor() / 100;
        if (mounted && rounded != _progress) {
          setState(() => _progress = rounded);
        }
      },
    );
    if (!mounted || !_onScreen) {
      return 'Версію ${update.version} завантажено. Натисніть, щоб установити';
    }
    await updater.install(file);
    return 'Підтвердьте встановлення версії ${update.version}';
  }

  @override
  Widget build(BuildContext context) {
    final version = ref.watch(appVersionProvider).value;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          FocusFrame(
            child: ListTile(
              leading: const Icon(Icons.system_update_alt),
              title: const Text('Оновити застосунок'),
              subtitle: Text(
                _message ?? (version == null ? '' : 'Версія $version'),
              ),
              // Вимкнений рядок загубив би фокус пульта.
              onTap: _update,
            ),
          ),
          if (_busy) LinearProgressIndicator(value: _progress),
        ],
      ),
    );
  }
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
          'by TMDB.\n'
          'Учасники кінонагород — з film-awards-db, oscar_data, Вікіпедії '
          '(CC BY-SA 4.0) і Wikidata.',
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
  final _passwordField = GlobalKey<RemoteFieldState>();
  final _card = FocusNode(canRequestFocus: false, skipTraversal: true);

  /// «Увійти» або «Вийти», залежно від стану.
  final _button = FocusNode();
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
    _card.dispose();
    _button.dispose();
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
    // Поля або кнопка під фокусом пульта зараз зникнуть.
    final keepFocus =
        ref.read(isTvProvider) && signedIn != _signedIn && _card.hasFocus;
    setState(() {
      _busy = false;
      _signedIn = signedIn;
      _message = message;
    });
    if (!keepFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _button.requestFocus();
    });
  }

  Future<void> _login() async {
    if (_busy) return;
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _message = 'введіть логін і пароль');
      return;
    }
    // Без фокуса пульт перескочив би до наступної картки.
    if (ref.read(isTvProvider)) {
      _button.requestFocus();
    } else {
      FocusScope.of(context).unfocus();
    }
    await _check(
      () => widget.source.login(username, password),
      authRequired: 'логін або пароль не прийнято',
    );
    if (!mounted) return;
    _password.clear();
    if (!_signedIn) return;
    // Ключ у збережених файлах належить попередньому акаунту.
    unawaited(_forgetTorrents());
    await ref.read(libraryStoreProvider).clearAvailability();
    if (!mounted) return;
    ref.read(searchProvider.notifier).refresh();
    await ref.read(homeProvider.notifier).refresh();
  }

  Future<void> _forgetTorrents() async {
    try {
      await ref.read(torrentFilesProvider).clear();
    } catch (e) {
      appLog.add('Торент-файли', e);
    }
  }

  Future<void> _logout() async {
    if (_busy) return;
    unawaited(_forgetTorrents());
    await widget.source.logout();
    await _check(widget.source.verify);
  }

  @override
  Widget build(BuildContext context) {
    // Вимкнена кнопка загубила б фокус пульта.
    final disabled = _busy && !ref.watch(isTvProvider);
    return Focus(
      focusNode: _card,
      child: Card(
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
                  focusNode: _button,
                  onPressed: disabled ? null : _logout,
                  child: const Text('Вийти'),
                )
              else ...[
                RemoteField(
                  controller: _username,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _passwordField.currentState?.edit(),
                  decoration: const InputDecoration(labelText: 'Логін'),
                ),
                RemoteField(
                  key: _passwordField,
                  controller: _password,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _login(),
                  decoration: const InputDecoration(labelText: 'Пароль'),
                ),
                FilledButton(
                  focusNode: _button,
                  onPressed: disabled ? null : _login,
                  child: const Text('Увійти'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
