import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'accounts_page.dart';
import 'search_page.dart';

enum HomeTab {
  search('Пошук', Icons.search),
  accounts('Акаунти', Icons.manage_accounts_outlined);

  const HomeTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

final homeTabProvider = NotifierProvider<HomeTabNotifier, HomeTab>(
  HomeTabNotifier.new,
);

class HomeTabNotifier extends Notifier<HomeTab> {
  @override
  HomeTab build() => HomeTab.search;

  void open(HomeTab tab) => state = tab;
}

/// Навігаційне меню: знизу на телефоні, збоку на широкому екрані.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  static const _railWidth = 600.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(homeTabProvider);
    void open(int index) =>
        ref.read(homeTabProvider.notifier).open(HomeTab.values[index]);
    final wide = MediaQuery.sizeOf(context).width >= _railWidth;
    // Пошук лишається в пам'яті, щоб не губити результати.
    final body = IndexedStack(
      index: tab.index,
      children: [
        const SearchPage(),
        if (tab == HomeTab.accounts)
          const AccountsPage()
        else
          const SizedBox.shrink(),
      ],
    );
    return PopScope(
      canPop: tab == HomeTab.search,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) open(HomeTab.search.index);
      },
      child: Scaffold(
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
                    NavigationDestination(icon: Icon(t.icon), label: t.label),
                ],
              ),
      ),
    );
  }
}
