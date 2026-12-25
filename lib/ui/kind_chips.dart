import 'package:flutter/material.dart';

import '../search/models.dart';
import 'theme.dart';

/// Перемикач «Усе / Фільми / Серіали». null — усе.
class KindChips extends StatelessWidget {
  const KindChips({
    super.key,
    required this.selected,
    required this.onSelected,
    this.all = true,
  });

  final TitleKind? selected;
  final ValueChanged<TitleKind?> onSelected;

  /// Чи можна показати все разом.
  final bool all;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final kind in [if (all) null, ...TitleKind.values])
        ChoiceChip(
          label: Text(kind?.plural ?? 'Усе'),
          selected: kind == selected,
          showCheckmark: false,
          labelStyle: TextStyle(
            color: kind == selected ? AppColors.background : AppColors.text,
            fontWeight: FontWeight.w700,
          ),
          onSelected: (_) => onSelected(kind),
        ),
    ],
  );
}
