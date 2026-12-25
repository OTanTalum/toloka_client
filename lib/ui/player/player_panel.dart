import 'package:flutter/material.dart';

import '../common/theme.dart';

/// Панель поверх відео: на телефоні знизу, а на широкому екрані збоку, щоб
/// було видно відео.
Future<void> showPlayerPanel(BuildContext context, Widget panel) {
  if (MediaQuery.sizeOf(context).width < TileMetrics.tabletWidth) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      barrierColor: Colors.black26,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.65,
      ),
      builder: (_) => panel,
    );
  }
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Закрити',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (_, animation, _, child) => SlideTransition(
      position: animation.drive(
        Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOut)),
      ),
      child: child,
    ),
    pageBuilder: (_, _, _) => Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: 380,
        height: double.infinity,
        child: Material(
          color: AppColors.surface,
          child: Padding(padding: const EdgeInsets.only(top: 12), child: panel),
        ),
      ),
    ),
  );
}
