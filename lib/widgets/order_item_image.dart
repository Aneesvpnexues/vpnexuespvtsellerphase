import 'package:flutter/material.dart';

import '../data/image_urls.dart';
import '../data/product_image_url.dart';

/// Renders one order line's product photo from either a bundled asset
/// (`assets/...`, used by the sample orders) or a remote Cloudinary /
/// Supabase Storage URL (used by real orders).
///
/// Keeping both in one widget is what lets the My Orders thumbnails and the
/// Order Details item rows show the *same* image for the same [imageUrl]
/// without either screen knowing where the bytes come from.
class OrderItemImage extends StatelessWidget {
  const OrderItemImage({
    super.key,
    required this.imageUrl,
    required this.fallback,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.thumbWidth = 600,
  });

  /// `assets/order/tomatoes.png`, an `https://` URL, or null when the row
  /// has no photo stored.
  final String? imageUrl;

  /// Shown when there is no URL, the asset is missing, the network image
  /// is still loading, or the download failed.
  final Widget fallback;

  final double? width;
  final double? height;
  final BoxFit fit;

  /// CDN width requested for remote thumbnails.
  final int thumbWidth;

  @override
  Widget build(BuildContext context) {
    final String url = (imageUrl ?? '').trim();
    if (url.isEmpty) return fallback;

    if (url.startsWith('assets/')) {
      return Image.asset(
        url,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stackTrace) => fallback,
      );
    }

    final String resolved = ImageUrls.remap(url, width: thumbWidth);
    return Image.network(
      optimizeProductImageUrl(resolved, width: thumbWidth),
      width: width,
      height: height,
      fit: fit,
      filterQuality: FilterQuality.low,
      gaplessPlayback: true,
      cacheWidth: thumbWidth,
      errorBuilder: (context, error, stackTrace) => fallback,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return fallback;
      },
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : fallback,
    );
  }
}
