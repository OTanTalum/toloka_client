import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../home/home_page.dart';
import '../home/home_state.dart';
import 'motion.dart';
import 'theme.dart';

/// Ряди й скріншоти можна тягнути мишею. Сторінки — ні: досить миші зсунутися
/// під час кліку на два пікселі, і замість кнопки спрацювало б прокручування.
class MouseDrag extends StatelessWidget {
  const MouseDrag({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context)
        .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
    child: child,
  );
}

/// Клавіші й кнопки миші, спільні для всіх екранів: Esc, Alt+← та бокова кнопка
/// миші повертають назад, F5 оновлює новинки, Ctrl+F відкриває пошук.
class DesktopShortcuts extends ConsumerWidget {
  const DesktopShortcuts({
    super.key,
    required this.navigator,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void back() => navigator.currentState?.maybePop();
    bool atHome() => !(navigator.currentState?.canPop() ?? false);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.buttons & kBackMouseButton != 0) back();
      },
      child: CallbackShortcuts(
        bindings: {
          // У розділі Esc нікуди не веде: у полі пошуку він лише заважав би.
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!atHome()) back();
          },
          const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): back,
          const SingleActivator(LogicalKeyboardKey.f5): () {
            if (atHome()) ref.read(homeProvider.notifier).refresh();
          },
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
            if (atHome()) {
              ref.read(homeTabProvider.notifier).open(HomeTab.search);
            }
          },
        },
        child: child,
      ),
    );
  }
}

/// Стрілки по краях ряду, коли над ним миша.
class RailArrows extends StatefulWidget {
  const RailArrows({super.key, required this.enabled, required this.builder});

  final bool enabled;
  final Widget Function(ScrollController? controller) builder;

  @override
  State<RailArrows> createState() => _RailArrowsState();
}

class _RailArrowsState extends State<RailArrows> {
  final _scroll = ScrollController();
  bool _hovered = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _move(int direction) {
    final position = _scroll.position;
    // Крайня плитка лишається на екрані, щоб не загубити місце.
    final target =
        (_scroll.offset + direction * position.viewportDimension * 0.8).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
    final duration = motion(context, 300);
    if (duration == Duration.zero) return _scroll.jumpTo(target);
    _scroll.animateTo(target, duration: duration, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.builder(null);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          MouseDrag(child: widget.builder(_scroll)),
          if (_hovered)
            ListenableBuilder(
              listenable: _scroll,
              builder: (_, _) {
                final position = _scroll.hasClients ? _scroll.position : null;
                if (position == null || !position.hasContentDimensions) {
                  return const SizedBox.shrink();
                }
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _arrow(-1, shown: position.extentBefore > 0),
                    _arrow(1, shown: position.extentAfter > 0),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _arrow(int direction, {required bool shown}) => shown
      ? Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          // Клавіатура ходить самими плитками.
          child: ExcludeFocus(
            child: IconButton(
              style: IconButton.styleFrom(
                backgroundColor: AppColors.background.withValues(alpha: 0.8),
                foregroundColor: AppColors.text,
                fixedSize: const Size.square(44),
              ),
              tooltip: direction < 0 ? 'Назад' : 'Далі',
              icon: Icon(
                direction < 0 ? Icons.chevron_left : Icons.chevron_right,
              ),
              onPressed: () => _move(direction),
            ),
          ),
        )
      : const SizedBox.shrink();
}
