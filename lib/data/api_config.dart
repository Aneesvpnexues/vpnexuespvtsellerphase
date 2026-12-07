import 'dart:convert';

import 'package:flutter/services.dart';

class ApiConfig {
  const ApiConfig._();

  static const String _configuredSupabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
  );
  static const String _configuredSupabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );
  static const String _configuredApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
  );
  static const String _configuredCloudinaryCloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
  );
  static const String _configuredCloudinaryUploadPreset =
      String.fromEnvironment('CLOUDINARY_UPLOAD_PRESET');
  static const String _configuredCloudinaryFolder = String.fromEnvironment(
    'CLOUDINARY_FOLDER',
  );

  // Delivery Partner integration. The base URL is deliberately separate from
  // the Supabase/Seller backend: this app must never carry a Delivery Partner
  // service key, so the URL is the only thing configured here. The sync switch
  // is off by default so the existing order-confirmation flow is unchanged
  // until the API contract has been agreed and an endpoint exists.
  static const String _configuredDeliveryPartnerApiBaseUrl =
      String.fromEnvironment('DELIVERY_PARTNER_API_BASE_URL');
  static const String _configuredDeliveryPartnerOrdersPath =
      String.fromEnvironment(
        'DELIVERY_PARTNER_ORDERS_PATH',
        defaultValue: '/v1/seller/orders',
      );
  static const bool _configuredDeliveryPartnerSyncEnabled =
      bool.fromEnvironment(
        'DELIVERY_PARTNER_SYNC_ENABLED',
        defaultValue: false,
      );
  static const String _configuredDeliveryPartnerApiKey =
      String.fromEnvironment('DELIVERY_PARTNER_API_KEY');
  static const String _configuredDeliveryPartnerSampleHandoverCode =
      String.fromEnvironment(
        'DELIVERY_PARTNER_SAMPLE_HANDOVER_CODE',
        defaultValue: '1234',
      );

  // Buyer-created orders reach this shared database with an empty
  // `seller_id` until the buyer backend has a seller mapping. Showing those
  // unassigned rows is what makes the two apps usable together in a
  // single-seller deployment. Set SELLER_INCLUDE_UNASSIGNED_ORDERS=false
  // once every order is attributed to a seller.
  static const bool _configuredIncludeUnassignedOrders =
      bool.fromEnvironment(
        'SELLER_INCLUDE_UNASSIGNED_ORDERS',
        defaultValue: true,
      );

  static String _runtimeSupabaseUrl = '';
  static String _runtimeSupabaseAnonKey = '';
  static String _runtimeCloudinaryCloudName = '';
  static String _runtimeCloudinaryUploadPreset = '';
  static String _runtimeCloudinaryFolder = '';
  static String _runtimeDeliveryPartnerApiBaseUrl = '';
  static String _runtimeDeliveryPartnerOrdersPath = '';
  static bool? _runtimeDeliveryPartnerSyncEnabled;
  static String _runtimeDeliveryPartnerApiKey = '';
  static String _runtimeDeliveryPartnerSampleHandoverCode = '';
  static bool _loaded = false;

  /// Loads the optional local `assets/config/*.json` files so the app works
  /// with `flutter run` without requiring --dart-define arguments.
  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final Object? decoded = jsonDecode(
        await rootBundle.loadString('assets/config/supabase.json'),
      );
      if (decoded is Map) {
        _runtimeSupabaseUrl = (decoded['SUPABASE_URL'] ?? '').toString().trim();
        _runtimeSupabaseAnonKey = (decoded['SUPABASE_ANON_KEY'] ?? '')
            .toString()
            .trim();
      }
    } catch (_) {
      // Fall back to the compile-time values when the local file is absent.
    }
    try {
      final Object? decoded = jsonDecode(
        await rootBundle.loadString('assets/config/cloudinary.json'),
      );
      if (decoded is Map) {
        _runtimeCloudinaryCloudName = (decoded['CLOUDINARY_CLOUD_NAME'] ?? '')
            .toString()
            .trim();
        _runtimeCloudinaryUploadPreset =
            (decoded['CLOUDINARY_UPLOAD_PRESET'] ?? '').toString().trim();
        _runtimeCloudinaryFolder = (decoded['CLOUDINARY_FOLDER'] ?? '')
            .toString()
            .trim();
      }
    } catch (_) {
      // Cloudinary is optional until the seller adds a product photo.
    }
    try {
      final Object? decoded = jsonDecode(
        await rootBundle.loadString('assets/config/delivery_partner.json'),
      );
      if (decoded is Map) {
        _runtimeDeliveryPartnerApiBaseUrl =
            (decoded['DELIVERY_PARTNER_API_BASE_URL'] ?? '').toString().trim();
        _runtimeDeliveryPartnerOrdersPath =
            (decoded['DELIVERY_PARTNER_ORDERS_PATH'] ?? '').toString().trim();
        final Object? syncRaw = decoded['DELIVERY_PARTNER_SYNC_ENABLED'];
        if (syncRaw is bool) {
          _runtimeDeliveryPartnerSyncEnabled = syncRaw;
        }
        _runtimeDeliveryPartnerApiKey =
            (decoded['DELIVERY_PARTNER_API_KEY'] ?? '').toString().trim();
        _runtimeDeliveryPartnerSampleHandoverCode =
            (decoded['DELIVERY_PARTNER_SAMPLE_HANDOVER_CODE'] ?? '')
                .toString()
                .trim();
      }
    } catch (_) {
      // Delivery Partner config is optional until local/dev sync is enabled.
    }
  }

  static String get supabaseUrl {
    final String runtime = _runtimeSupabaseUrl;
    if (runtime.isNotEmpty) return runtime;
    return _configuredSupabaseUrl.trim();
  }

  static String get supabaseAnonKey {
    final String runtime = _runtimeSupabaseAnonKey;
    if (runtime.isNotEmpty) return runtime;
    return _configuredSupabaseAnonKey.trim();
  }

  static bool get hasSupabaseCredentials =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  static String get cloudinaryCloudName {
    final String runtime = _runtimeCloudinaryCloudName;
    if (runtime.isNotEmpty) return runtime;
    return _configuredCloudinaryCloudName.trim();
  }

  static String get cloudinaryUploadPreset {
    final String runtime = _runtimeCloudinaryUploadPreset;
    if (runtime.isNotEmpty) return runtime;
    return _configuredCloudinaryUploadPreset.trim();
  }

  static String get cloudinaryFolder {
    final String runtime = _runtimeCloudinaryFolder;
    if (runtime.isNotEmpty) return runtime;
    return _configuredCloudinaryFolder.trim();
  }

  static bool get hasCloudinaryCredentials =>
      cloudinaryCloudName.isNotEmpty && cloudinaryUploadPreset.isNotEmpty;

  /// Base URL of the agreed Delivery Partner endpoint (no trailing slash).
  /// Empty until the integration is configured at build time.
  static String get deliveryPartnerApiBaseUrl {
    final String runtime = _runtimeDeliveryPartnerApiBaseUrl;
    if (runtime.isNotEmpty) return _trimSlash(runtime);
    return _trimSlash(_configuredDeliveryPartnerApiBaseUrl.trim());
  }

  /// Path of the seller-order ingestion endpoint, always starting with `/`.
  static String get deliveryPartnerOrdersPath {
    final String raw = _runtimeDeliveryPartnerOrdersPath.isNotEmpty
        ? _runtimeDeliveryPartnerOrdersPath
        : _configuredDeliveryPartnerOrdersPath.trim();
    if (raw.isEmpty) return '/v1/seller/orders';
    return raw.startsWith('/') ? raw : '/$raw';
  }

  /// Temporary sample handover OTP. The partner app shows this code and the
  /// seller enters it to confirm the package handover. Replace with a
  /// per-order secret before production.
  static String get deliveryPartnerSampleHandoverCode {
    final String code = _runtimeDeliveryPartnerSampleHandoverCode.isNotEmpty
        ? _runtimeDeliveryPartnerSampleHandoverCode
        : _configuredDeliveryPartnerSampleHandoverCode.trim();
    return code.isEmpty ? '1234' : code;
  }

  /// Whether the confirmation flow should require a Delivery Partner
  /// acknowledgement before marking an order confirmed.
  ///
  /// Default false: the existing local confirmation flow keeps working while
  /// the API contract is being agreed. Turn this on only together with a
  /// configured [deliveryPartnerApiBaseUrl].
  static bool get deliveryPartnerSyncEnabled =>
      _runtimeDeliveryPartnerSyncEnabled ??
      _configuredDeliveryPartnerSyncEnabled;

  /// Optional shared secret for the Seller → Delivery Partner route. The
  /// secret belongs in the build/CI configuration, never in source control.
  static String get deliveryPartnerApiKey =>
      _runtimeDeliveryPartnerApiKey.isNotEmpty
      ? _runtimeDeliveryPartnerApiKey
      : _configuredDeliveryPartnerApiKey.trim();

  static bool get hasDeliveryPartnerApi => deliveryPartnerApiBaseUrl.isNotEmpty;

  /// Whether orders with no `seller_id` are shown to the signed-in seller.
  static bool get includeUnassignedOrders =>
      _configuredIncludeUnassignedOrders;

  static const String _defaultApiBaseUrl =
      'https://vpnexues-seller-backend.onrender.com';

  static String get apiBaseUrl {
    final configured = _configuredApiBaseUrl.trim();
    return _trimSlash(configured.isNotEmpty ? configured : _defaultApiBaseUrl);
  }

  static String _trimSlash(String value) {
    return value.replaceFirst(RegExp(r'/+$'), '');
  }
}
