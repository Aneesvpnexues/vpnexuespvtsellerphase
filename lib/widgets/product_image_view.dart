import 'package:flutter/material.dart';

import '../data/product_image_url.dart';
import '../data/product_store.dart';
import '../l10n/app_strings.dart';

class ProductImageView extends StatelessWidget {
  const ProductImageView({
    super.key,
    required this.product,
    this.fit = BoxFit.cover,
    this.placeholder,
  });

  final Product product;
  final BoxFit fit;
  final Widget? placeholder;

  @override
  Widget build(BuildContext context) {
    final ProductPhoto? photo = product.coverPhoto;
    if (photo != null) {
      return Image.memory(
        photo.bytes,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            placeholder ?? const _ImageFallback(),
      );
    }
    final String? url = product.coverImageUrl;
    if (url != null && url.isNotEmpty) {
      // List thumbnails: ask the CDN for a 600px-wide, auto-format copy so
      // the grid never downloads a full-resolution original.
      return Image.network(
        optimizeProductImageUrl(url, width: 600),
        key: ValueKey<String>('product-image-${product.id}'),
        fit: fit,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        cacheWidth: 600,
        errorBuilder: (context, error, stackTrace) =>
            placeholder ?? const _ImageFallback(),
        // While the bytes are in flight (or the CDN is still decoding them)
        // draw a neutral tile. Showing the "No image" fallback here made a
        // perfectly valid photo look missing whenever the list rebuilt.
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return placeholder ?? const _ImageLoadingPlaceholder();
        },
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return placeholder ?? const _ImageLoadingPlaceholder();
        },
      );
    }
    return placeholder ?? const _ImageFallback();
  }
}

/// Neutral tile shown while a remote product photo is downloading. It carries
/// no "No image" copy on purpose: a slow network is not a missing image.
class _ImageLoadingPlaceholder extends StatelessWidget {
  const _ImageLoadingPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(color: Color(0xFFE6EFE1));
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFFE6EFE1),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.image_not_supported_outlined,
                  size: 24,
                  color: Color(0xFF6E8C5D),
                ),
                const SizedBox(height: 4),
                Text(
                  AppStrings.trOf(context, 'No image'),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF6E8C5D),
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
