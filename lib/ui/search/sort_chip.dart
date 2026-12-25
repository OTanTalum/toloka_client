import 'package:flutter/material.dart';

import '../../search/models.dart';
import '../common/focus_cue.dart';
import '../common/theme.dart';

/// Показує поточний порядок і дає вибрати інший.
class SortChip extends StatefulWidget {
  const SortChip({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<SortOrder> options;
  final SortOrder selected;
  final ValueChanged<SortOrder> onSelected;

  @override
  State<SortChip> createState() => _SortChipState();
}

class _SortChipState extends State<SortChip> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    // Інакше після закриття панелі фокус отримує поле вводу.
    _focus.requestFocus();
    final picked = await showModalBottomSheet<SortOrder>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final order in widget.options)
                FocusFrame(
                  child: ListTile(
                    autofocus: order == widget.selected,
                    selected: order == widget.selected,
                    leading: Icon(
                      order == widget.selected ? Icons.check : null,
                      color: AppColors.accent,
                    ),
                    title: Text(order.label),
                    onTap: () => Navigator.pop(context, order),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) widget.onSelected(picked);
  }

  @override
  Widget build(BuildContext context) => ActionChip(
    focusNode: _focus,
    avatar: const ChipIcon(Icons.sort),
    label: Text(widget.selected.label),
    tooltip: 'Сортування',
    onPressed: _choose,
  );
}
