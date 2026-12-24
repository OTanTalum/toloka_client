import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'accounts_page.dart';
import 'device.dart';
import 'library_page.dart';
import 'search_page.dart';
import 'start_page.dart';
import 'theme.dart';
import 'tv_layout.dart';

enum HomeTab {
  home('Головна', Icons.home_outlined, Icons.home),
  search('Пошук', Icons.search, Icons.search),
  library('Моє', Icons.bookmark_border, Icons.bookmark),
  settings('Налаштування', Icons.settings_outlined, Icons.settings);

  const HomeTab(this.label, this.icon, this.selectedIcon);
  final String label;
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

/// Меню: знизу на телефоні, збоку на планшеті й телевізорі.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  /// Відкриті розділи лишаються в пам'яті разом із прокручуванням.
  final _visited = <HomeTab>{};

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(homeTabProvider);
    final tv = ref.watch(isTvProvider);
    _visited.add(tab);
    void open(int index) =>
        ref.read(homeTabProvider.notifier).open(HomeTab.values[index]);
    final wide = MediaQuery.sizeOf(context).width >= TileMetrics.tabletWidth;
    final body = IndexedStack(
      index: tab.index,
      children: [
        for (final t in HomeTab.values)
          ExcludeFocus(
            excluding: t != tab,
            child: _visited.contains(t) ? _page(t) : const SizedBox.shrink(),
          ),
      ],
    );
    return PopScope(
      canPop: tab == HomeTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) open(HomeTab.home.index);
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
                        selectedIndex: tab.index,
                        onDestinationSelected: open,
                        labelType: NavigationRailLabelType.all,
                        destinations: [
                          for (final t in HomeTab.values)
                            NavigationRailDestination(
                              icon: Icon(t.icon),
                              selectedIcon: Icon(t.selectedIcon),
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
                  : NavigationBar(
                      selectedIndex: tab.index,
                      onDestinationSelected: open,
                      destinations: [
                        for (final t in HomeTab.values)
                          NavigationDestination(
                            icon: Icon(t.icon),
                            selectedIcon: Icon(t.selectedIcon),
                            label: t.label,
                          ),
                      ],
                    ),
            ),
    );
  }

  Widget _page(HomeTab tab) => switch (tab) {
    HomeTab.home => const StartPage(),
    HomeTab.search => const SearchPage(),
    HomeTab.library => const LibraryPage(),
    HomeTab.settings => const AccountsPage(),
  };
}
