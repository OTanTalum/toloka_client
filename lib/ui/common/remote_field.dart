import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'device.dart';

/// Поле вводу, з якого можна вийти пультом.
///
/// На телевізорі екранна клавіатура з'являється лише після OK: інакше вона
/// закривала б екран на кожному полі, повз яке проходить фокус.
class RemoteField extends ConsumerStatefulWidget {
  const RemoteField({
    super.key,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onEditingComplete,
    this.onSubmitted,
    this.decoration = const InputDecoration(),
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool obscureText;
  final bool autocorrect;
  final bool enableSuggestions;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;

  /// На телевізорі не викликається: фокус лишається на полі.
  final VoidCallback? onEditingComplete;
  final ValueChanged<String>? onSubmitted;
  final InputDecoration decoration;

  @override
  ConsumerState<RemoteField> createState() => RemoteFieldState();
}

class RemoteFieldState extends ConsumerState<RemoteField> {
  FocusNode? _ownFocus;
  bool _typing = false;

  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void dispose() {
    _ownFocus?.dispose();
    super.dispose();
  }

  /// Переводить фокус на поле й відкриває клавіатуру.
  void edit() {
    if (_typing && _focus.hasFocus) {
      // Клавіатуру могли закрити кнопкою «Назад».
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      return;
    }
    setState(() => _typing = true);
    _focus.requestFocus();
  }

  void _stop() {
    if (_typing) setState(() => _typing = false);
  }

  void _move(TraversalDirection direction) =>
      FocusManager.instance.primaryFocus?.focusInDirection(direction);

  @override
  Widget build(BuildContext context) {
    final tv = ref.watch(isTvProvider);
    final idle = tv && !_typing;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) _stop();
      },
      child: CallbackShortcuts(
        // Інакше поле вводу не відпускає фокус пульта.
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _move(TraversalDirection.down),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _move(TraversalDirection.up),
          if (tv)
            const SingleActivator(
              LogicalKeyboardKey.select,
              includeRepeats: false,
            ): edit,
          if (idle) ...{
            const SingleActivator(
              LogicalKeyboardKey.enter,
              includeRepeats: false,
            ): edit,
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _move(TraversalDirection.left),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _move(TraversalDirection.right),
          },
        },
        child: TextField(
          controller: widget.controller,
          focusNode: _focus,
          autofocus: widget.autofocus,
          readOnly: idle,
          obscureText: widget.obscureText,
          autocorrect: widget.autocorrect,
          enableSuggestions: widget.enableSuggestions,
          keyboardType: widget.keyboardType,
          textInputAction: widget.textInputAction,
          onTap: tv ? edit : null,
          onChanged: widget.onChanged,
          // Стандартна дія знімає фокус, і пульт губить своє місце.
          onEditingComplete: tv ? _stop : widget.onEditingComplete,
          onSubmitted: widget.onSubmitted,
          decoration: widget.decoration,
        ),
      ),
    );
  }
}
