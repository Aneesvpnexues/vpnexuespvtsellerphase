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
      return Image.memory(photo.bytes, fit: fit);
    }
    final String? url = product.coverImageUrl;
    if (url != null && url.isNotEmpty) {
      // List thumbnails: ask the CDN for a 600px-wide, auto-format copy so
      // the grid never downloads a full-resolution original.
      return Image.network(
        optimizeProductImageUrl(url, width: 600),
        fit: fit,
        errorBuilder: (context, error, stackTrace) =>
            placeholder ?? const _ImageFallback(),
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return Stack(
            fit: StackFit.expand,
            children: [
              placeholder ?? const _ImageFallback(),
              const Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ],
          );
        },
      );
    }
    return placeholder ?? const _ImageFallback();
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
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.image_not_supported_outlined,
                  size: 24, color: Color(0xFF6E8C5D)),
              const SizedBox(height: 4),
              Text(
                AppStrings.trOf(context, 'No image available'),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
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
    );
  }
}
