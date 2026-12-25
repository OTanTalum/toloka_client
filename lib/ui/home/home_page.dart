import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../storage/library_store.dart';
import '../advisor/advisor_page.dart';
import '../advisor/advisor_state.dart';
import '../advisor/random_page.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../common/theme.dart';
import '../common/tv_layout.dart';
import '../library/library_page.dart';
import '../library/waiting_state.dart';
import '../search/search_page.dart';
import '../settings/accounts_page.dart';
import 'home_state.dart';
import 'start_page.dart';

enum HomeTab {
  home('Головна', Icons.home_outlined, Icons.home),
  search('Пошук', Icons.search, Icons.search),
  advisor('Радник', Icons.theaters_outlined, Icons.theaters),
  random('Рандом', Icons.casino_outlined, Icons.casino),
  library('Моє', Icons.bookmark_border, Icons.bookmark),
  settings(
    'Налаштування',
    Icons.settings_outlined,
    Icons.settings,
    short: 'Налашт.',
  );

  const HomeTab(this.label, this.icon, this.selectedIcon, {String? short})
    : shortLabel = short ?? label;
  final String label;

  /// Для меню телефона: шість повних назв на ньому не вміщуються.
  final String shortLabel;
  final IconData icon;
  final IconData selectedIcon;
}

final homeTabProvider = NotifierProvider<HomeTabNotifier, HomeTab>(
  HomeTabNotifier.new,
);

class HomeTabNotifier extends Notifier<HomeTab> {
  @override
  HomeTab build() => HomeTab.home;

  void open(HomeTab tab) => state = tab;
}

/// Значок розділу. На «Моє» видно, скільки очікуваних фільмів з'явилося.
class TabIcon extends ConsumerWidget {
  const TabIcon({
    super.key,
    required this.tab,
    this.selected = false,
    this.color,
    this.label,
  });

  final HomeTab tab;
  final bool selected;
  final Color? color;
  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = tab == HomeTab.library
        ? ref.watch(waitingProvider.select((w) => w.value?.arrived.length ?? 0))
        : 0;
    // Меню планшета й комп'ютера не має свого вигляду для фокуса.
    final focused =
        Focus.of(context).hasFocus && FocusCue.visible && color == null;
    final icon = Badge(
      isLabelVisible: count > 0,
      label: Text('$count'),
      backgroundColor: AppColors.accent,
      textColor: AppColors.background,
      child: Icon(
        selected ? tab.selectedIcon : tab.icon,
        color: focused ? AppColors.background : color,
        semanticLabel: label,
      ),
    );
    if (!focused) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        const Positioned(
          left: -16,
          right: -16,
          top: -4,
          bottom: -4,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: AppColors.focus,
              shape: StadiumBorder(),
            ),
          ),
        ),
        icon,
      ],
    );
  }
}

/// Меню: знизу на телефоні, збоку на планшеті й телевізорі.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with SingleTickerProviderStateMixin {
  /// Відкриті розділи лишаються в пам'яті разом із прокручуванням.
  final _visited = <HomeTab>{};
  late final _switch = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );

  @override
  void dispose() {
    _switch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(homeTabProvider);
    final tv = ref.watch(isTvProvider);
    _visited.add(tab);
    ref.listen(homeTabProvider, (_, _) {
      if (!MediaQuery.disableAnimationsOf(context)) _switch.forward(from: 0);
    });
    // Тримає перевірку очікуваних фільмів, доки застосунок відкрито.
    ref.listen(waitingProvider, (before, now) {
      final known = {
        for (final e in before?.value?.arrived ?? const <WaitingEntry>[])
          e.title.id,
      };
      // Перше завантаження — не новина: про це каже позначка в меню.
      if (before?.value == null) return;
      for (final entry in now.value?.arrived ?? const <WaitingEntry>[]) {
        if (known.contains(entry.title.id)) continue;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('На трекерах з’явилося: ${entry.title.title}'),
            action: SnackBarAction(
              label: 'Відкрити',
              onPressed: () => ref.openArrived(entry),
            ),
          ),
        );
      }
    });
    void open(int index) =>
        ref.read(homeTabProvider.notifier).open(HomeTab.values[index]);
    final wide = MediaQuery.sizeOf(context).width >= TileMetrics.tabletWidth;
    final body = FadeTransition(
      opacity: _switch.drive(CurveTween(curve: Curves.easeOut)),
      child: IndexedStack(
        index: tab.index,
        children: [
          for (final t in HomeTab.values)
            ExcludeFocus(
              excluding: t != tab,
              // У схованих розділах анімації стоять.
              child: TickerMode(
                enabled: t == tab,
                child: _visited.contains(t)
                    ? _page(t)
                    : const SizedBox.shrink(),
              ),
            ),
        ],
      ),
    );
    return PopScope(
      canPop: tab == HomeTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // З результатів радника «Назад» веде до вибору фільмів.
        if (tab == HomeTab.advisor &&
            ref.read(advisorProvider.notifier).back()) {
          return;
        }
        open(HomeTab.home.index);
      },
      child: tv
          ? TvShell(selected: tab, onSelected: open, child: body)
          : Scaffold(
              body: Row(
                children: [
                  if (wide)
                    SafeArea(
                      right: false,
                      child: NavigationRail(
                        // Телефон боком нижчий за меню з великим шрифтом.
                        scrollable: true,
                        selectedIndex: tab.index,
                        onDestinationSelected: open,
                        labelType: NavigationRailLabelType.all,
                        // Мишею не потягнеш сторінку вниз, щоб оновити.
                        trailing: ref.watch(isDesktopProvider)
                            ? IconButton(
                                tooltip: 'Оновити новинки (F5)',
                                icon: const Icon(Icons.refresh),
                                onPressed: ref
                                    .read(homeProvider.notifier)
                                    .refresh,
                              )
                            : null,
                        destinations: [
                          for (final t in HomeTab.values)
                            NavigationRailDestination(
                              icon: TabIcon(tab: t),
                              selectedIcon: TabIcon(tab: t, selected: true),
                              label: Text(t.label),
                            ),
                        ],
                      ),
                    ),
                  Expanded(child: body),
                ],
              ),
              bottomNavigationBar: wide
                  ? null
                  : MediaQuery.withClampedTextScaling(
                      // Назва має вміститися в шосту частину екрана.
                      maxScaleFactor: MediaQuery.sizeOf(context).width / 360,
                      child: NavigationBar(
                        selectedIndex: tab.index,
                        onDestinationSelected: open,
                        destinations: [
                          for (final t in HomeTab.values)
                            NavigationDestination(
                              icon: TabIcon(tab: t),
                              selectedIcon: TabIcon(tab: t, selected: true),
                              label: t.shortLabel,
                              tooltip: t.label,
                            ),
                        ],
                      ),
                    ),
            ),
    );
  }

  Widget _page(HomeTab tab) => switch (tab) {
    HomeTab.home => const StartPage(),
    HomeTab.search => const SearchPage(),
    HomeTab.advisor => const AdvisorPage(),
    HomeTab.random => const RandomPage(),
    HomeTab.library => const LibraryPage(),
    HomeTab.settings => const AccountsPage(),
  };
}
