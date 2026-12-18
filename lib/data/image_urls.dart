/// Remaps dead old-Supabase product image URLs to the working Cloudinary mirror.
///
/// Buyer app uses the same layout: old Supabase public URLs are rewritten to
/// `android_imgs/<category>/<slug>` on Cloudinary cloud `fgzik7eb`.
class ImageUrls {
  ImageUrls._();

  static const String _cloudName = 'fgzik7eb';
  static const String _cloudinaryBase =
      'https://res.cloudinary.com/$_cloudName/image/upload/f_webp,q_auto:eco';
  static const String _folder = 'android_imgs';
  static const String _supabasePublicMarker = '/storage/v1/object/public/';

  static String remap(String url, {int? width}) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;

    final idx = trimmed.indexOf(_supabasePublicMarker);
    if (idx >= 0) {
      var rest = trimmed.substring(idx + _supabasePublicMarker.length);
      final q = rest.indexOf('?');
      if (q >= 0) rest = rest.substring(0, q);

      final slash = rest.indexOf('/');
      if (slash < 0) return trimmed;
      var tail = rest.substring(slash + 1);
      tail = tail.replaceAll(
        RegExp(r'\.(jpeg|jpg|png|webp)$', caseSensitive: false),
        '',
      );
      if (tail.isEmpty) return trimmed;
      final resize = (width != null && width > 0) ? ',c_limit,w_$width' : '';
      return '$_cloudinaryBase$resize/$_folder/$tail';
    }

    // Legacy fallback.
    final legacyIdx = trimmed.indexOf('Product_img/');
    if (legacyIdx >= 0) {
      var tail = trimmed.substring(legacyIdx + 'Product_img/'.length);
      final q = tail.indexOf('?');
      if (q >= 0) tail = tail.substring(0, q);
      tail = tail.replaceAll(
        RegExp(r'\.(jpeg|jpg|png|webp)$', caseSensitive: false),
        '',
      );
      if (tail.isEmpty) return trimmed;
      final resize = (width != null && width > 0) ? ',c_limit,w_$width' : '';
      return '$_cloudinaryBase$resize/$_folder/$tail';
    }

    return trimmed;
  }
}
