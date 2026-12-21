import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import 'providers.dart';

/// Зображення з посту або заглушка того самого розміру.
class ReleasePreview extends ConsumerWidget {
  const ReleasePreview({super.key, required this.release});

  static const width = 96.0;
  static const height = 144.0;

  final Release release;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(previewProvider(release)).value;
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(child: Icon(Icons.movie_outlined)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: width,
        height: height,
        child: url == null
            ? placeholder
            : CachedNetworkImage(
                imageUrl: '$url',
                fit: BoxFit.cover,
                memCacheHeight:
                    (height * MediaQuery.devicePixelRatioOf(context)).round(),
                placeholder: (_, _) => placeholder,
                errorWidget: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}
