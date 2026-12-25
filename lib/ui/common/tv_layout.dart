import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../home/home_page.dart';
import 'motion.dart';
import 'theme.dart';

/// Бічне меню телевізора. Розкривається, коли на нього переходить фокус.
class TvShell extends StatefulWidget {
  const TvShell({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.child,
  });

  final HomeTab selected;
  final ValueChanged<int> onSelected;
  final Widget child;

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  static const _collapsed = 72.0;
  static const _expanded = 220.0;

  bool _open = false;
  HomeTab? _focused;

  void _select(HomeTab tab) {
    widget.onSelected(tab.index);
    // Після вибору розділу фокус переходить у нього, меню згортається.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => FocusManager.instance.primaryFocus?.focusInDirection(
        TraversalDirection.right,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        Positioned.fill(
          left: _collapsed,
          child: FocusTraversalGroup(child: widget.child),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (value) => setState(() => _open = value),
            child: AnimatedContainer(
              duration: motion(context, 180),
              curve: Curves.easeOutCubic,
              width: _open ? _expanded : _collapsed,
              color: _open ? AppColors.surface : AppColors.background,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 8,
                children: [for (final tab in HomeTab.values) _item(tab)],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _item(HomeTab tab) {
    final selected = tab == widget.selected;
    final focused = tab == _focused;
    final color = focused
        ? AppColors.background
        : selected
        ? AppColors.accent
        : AppColors.text;
    // Крайні пункти не випускають фокус угору чи вниз на сусідній екран.
    return CallbackShortcuts(
      bindings: {
        if (tab == HomeTab.values.first)
          const SingleActivator(LogicalKeyboardKey.arrowUp): () {},
        if (tab == HomeTab.values.last)
          const SingleActivator(LogicalKeyboardKey.arrowDown): () {},
      },
      child: Semantics(
        selected: selected,
        child: InkWell(
          borderRadius: tileRadius,
          onFocusChange: (value) => setState(() {
            if (value) {
              _focused = tab;
            } else if (_focused == tab) {
              _focused = null;
            }
          }),
          onTap: () => _select(tab),
          child: Container(
            height: 48,
            // Не чорнило InkWell: його закрило б тло меню.
            decoration: BoxDecoration(
              borderRadius: tileRadius,
              color: focused
                  ? AppColors.focus
                  : selected
                  ? AppColors.accent.withValues(alpha: 0.2)
                  : null,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  child: TabIcon(
                    tab: tab,
                    selected: selected,
                    color: color,
                    label: _open ? null : tab.label,
                  ),
                ),
                if (_open)
                  Expanded(
                    child: Text(
                      tab.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontWeight: focused || selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
