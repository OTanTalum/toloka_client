import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// Коли показувати, де фокус: завжди на телевізорі, а деінде лише поки
/// користуються клавіатурою. Після кліку чи дотику фокус виглядав би як вибір.
abstract final class FocusCue {
  static bool _tv = false;
  static final _keys = ValueNotifier(false);

  static bool get visible => _tv || _keys.value;

  static bool shows(Set<WidgetState> states) =>
      visible && states.contains(WidgetState.focused);

  /// Повертає функцію, яка припиняє стежити за клавішами.
  static VoidCallback attach({required bool tv}) {
    _tv = tv;
    _keys.value = false;
    bool onKey(KeyEvent event) {
      _keys.value = true;
      return false;
    }

    void onPointer(PointerEvent event) {
      if (event is PointerDownEvent) _keys.value = false;
    }

    final router = GestureBinding.instance.pointerRouter;
    HardwareKeyboard.instance.addHandler(onKey);
    router.addGlobalRoute(onPointer);
    // На телевізорі інакше до першого натискання пульта фокуса не видно.
    FocusManager.instance.highlightStrategy = tv
        ? FocusHighlightStrategy.alwaysTraditional
        : FocusHighlightStrategy.automatic;
    return () {
      HardwareKeyboard.instance.removeHandler(onKey);
      router.removeGlobalRoute(onPointer);
    };
  }
}

/// Біла рамка навколо рядка, всередині якого фокус.
class FocusFrame extends StatefulWidget {
  const FocusFrame({
    super.key,
    this.borderRadius = tileRadius,
    required this.child,
  });

  final BorderRadius borderRadius;
  final Widget child;

  @override
  State<FocusFrame> createState() => _FocusFrameState();
}

class _FocusFrameState extends State<FocusFrame> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: (focused) =>
        setState(() => _focused = focused && FocusCue.visible),
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: widget.borderRadius,
        border: _focused ? Border.all(color: AppColors.focus, width: 3) : null,
      ),
      // Рамка вже помітна, а на яскравому тлі губився б сірий текст.
      child: Theme(
        data: Theme.of(context).copyWith(focusColor: AppColors.focusRow),
        child: widget.child,
      ),
    ),
  );
}

/// Значок у чипі: на білому тлі фокуса темний.
class ChipIcon extends StatelessWidget {
  const ChipIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: FocusCue._keys,
    builder: (context, _) => Icon(
      icon,
      size: 18,
      color: Focus.of(context).hasFocus && FocusCue.visible
          ? AppColors.background
          : AppColors.accent,
    ),
  );
}
