import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/api_config.dart';
import '../data/delivery_order_payload.dart';
import 'auth_flow.dart';

/// A non-2xx or transport failure from the Delivery Partner API.
///
/// [retryable] is true for timeouts, network failures, 408, 429 and 5xx; the
/// caller may retry those with the same idempotency key. Validation and auth
/// failures must be fixed first.
class DeliveryPartnerException implements Exception {
  const DeliveryPartnerException(
    this.message, {
    this.statusCode,
    this.code,
    this.details,
    this.retryable = false,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final Object? details;
  final bool retryable;

  @override
  String toString() {
    final String status = statusCode == null ? '' : ' (HTTP $statusCode)';
    final String codeLabel = code == null ? '' : ' [$code]';
    return '$message$status$codeLabel';
  }
}

/// The Delivery Partner's acknowledgement of a synced seller order.
class DeliveryOrderSyncResult {
  const DeliveryOrderSyncResult({
    required this.deliveryOrderId,
    this.orderCode,
    this.status,
    this.raw = const <String, dynamic>{},
  });

  /// The partner-side UUID. This is the only id that may be used in a partner
  /// path such as `/v1/seller/orders/{id}/confirm`.
  final String deliveryOrderId;

  /// Human-readable partner order code, e.g. `VPN-2048`.
  final String? orderCode;

  /// Partner status at acknowledgement time, e.g. `created` or `assigned`.
  final String? status;

  final Map<String, dynamic> raw;

  factory DeliveryOrderSyncResult.fromJson(Map<String, dynamic> json) {
    final String id = DeliveryPartnerApi._firstString(json, const <String>[
      'delivery_order_id',
      'deliveryOrderId',
      'order_id',
      'orderId',
      'id',
    ]);
    if (id.isEmpty) {
      throw const DeliveryPartnerException(
        'The delivery partner did not return a delivery order id.',
        code: 'INVALID_RESPONSE',
      );
    }
    return DeliveryOrderSyncResult(
      deliveryOrderId: id,
      orderCode: DeliveryPartnerApi._firstString(json, const <String>[
        'order_code',
        'orderCode',
      ]),
      status: DeliveryPartnerApi._firstString(json, const <String>['status']),
      raw: json,
    );
  }
}

/// Thin HTTPS client for the agreed Delivery Partner seller-order endpoint.
///
/// Security boundaries:
///  * only an access token is sent (Firebase ID token by default) — never a
///    Supabase service-role key, partner JWT secret or database credential;
///  * no direct database access;
///  * the request body is never logged (it contains customer PII).
class DeliveryPartnerApi {
  DeliveryPartnerApi({
    http.Client? client,
    String? baseUrl,
    String? ordersPath,
    Future<String?> Function()? idTokenProvider,
  }) : _client = client ?? http.Client(),
       _baseUrl = (baseUrl ?? ApiConfig.deliveryPartnerApiBaseUrl).trim(),
       _ordersPath = (ordersPath ?? ApiConfig.deliveryPartnerOrdersPath).trim(),
       _idTokenProvider =
           idTokenProvider ?? AuthFlow.instance.getIdToken;

  static const Duration _timeout = Duration(seconds: 20);

  final http.Client _client;
  final String _baseUrl;
  final String _ordersPath;
  final Future<String?> Function() _idTokenProvider;

  bool get isConfigured => _baseUrl.isNotEmpty;

  /// Sends one confirmed delivery order.
  ///
  /// [idempotencyKey] must stay the same across retries so the partner can
  /// return the original acknowledgement instead of creating a second order.
  Future<DeliveryOrderSyncResult> syncConfirmedOrder(
    DeliveryOrderPayload payload, {
    required String idempotencyKey,
  }) async {
    if (!isConfigured) {
      throw const DeliveryPartnerException(
        'The delivery partner API is not configured.',
        code: 'NOT_CONFIGURED',
      );
    }
    if (idempotencyKey.trim().isEmpty) {
      throw const DeliveryPartnerException(
        'An idempotency key is required to send this order.',
        code: 'MISSING_IDEMPOTENCY_KEY',
      );
    }

    final Map<String, String> headers = await _buildHeaders(
      idempotencyKey: idempotencyKey,
    );

    final String base = _baseUrl.replaceFirst(RegExp(r'/+$'), '');
    final String path = _ordersPath.startsWith('/')
        ? _ordersPath
        : '/$_ordersPath';
    final Uri uri = Uri.parse('$base$path');
    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: headers,
            body: jsonEncode(payload.toJson()),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const DeliveryPartnerException(
        'The delivery partner timed out. Please try again.',
        code: 'TIMEOUT',
        retryable: true,
      );
    } catch (error) {
      debugPrint('[DeliveryPartnerApi] request failed: $error');
      throw const DeliveryPartnerException(
        'Could not reach the delivery partner. Please check your connection '
        'and try again.',
        code: 'NETWORK_ERROR',
        retryable: true,
      );
    }

    final Map<String, dynamic> body = _decodeObject(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _errorFromResponse(response.statusCode, body);
    }

    if (body.isEmpty) {
      throw const DeliveryPartnerException(
        'The delivery partner returned an empty response.',
        code: 'INVALID_RESPONSE',
        retryable: true,
      );
    }
    try {
      return DeliveryOrderSyncResult.fromJson(body);
    } on DeliveryPartnerException {
      rethrow;
    } catch (error) {
      debugPrint('[DeliveryPartnerApi] invalid success response: $error');
      throw const DeliveryPartnerException(
        'The delivery partner returned an unexpected response.',
        code: 'INVALID_RESPONSE',
        retryable: true,
      );
    }
  }

  /// Confirms the package handover with the 4-digit OTP shown in the partner
  /// app. The partner moves the order to `picked_up` on success.
  Future<void> confirmHandover({
    required String deliveryOrderId,
    required String sellerOrderId,
    required String code,
  }) async {
    if (!isConfigured) {
      throw const DeliveryPartnerException(
        'The delivery partner API is not configured.',
        code: 'NOT_CONFIGURED',
      );
    }
    final String base = _baseUrl.replaceFirst(RegExp(r'/+$'), '');
    final String basePath = _ordersPath.startsWith('/')
        ? _ordersPath
        : '/$_ordersPath';
    final Uri uri = Uri.parse(
      '$base$basePath/${Uri.encodeComponent(deliveryOrderId)}/handover',
    );
    final Map<String, String> headers = await _buildHeaders(
      idempotencyKey: '$sellerOrderId:handover',
    );

    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: headers,
            body: jsonEncode(<String, dynamic>{
              'code': code,
              'seller_order_id': sellerOrderId,
            }),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const DeliveryPartnerException(
        'The delivery partner timed out. Please try again.',
        code: 'TIMEOUT',
        retryable: true,
      );
    } catch (error) {
      debugPrint('[DeliveryPartnerApi] handover request failed: $error');
      throw const DeliveryPartnerException(
        'Could not reach the delivery partner. Please check your connection '
        'and try again.',
        code: 'NETWORK_ERROR',
        retryable: true,
      );
    }

    final Map<String, dynamic> body = _decodeObject(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _errorFromResponse(response.statusCode, body);
    }
  }

  /// Auth headers shared by the ingest and handover calls.
  Future<Map<String, String>> _buildHeaders({
    String? idempotencyKey,
  }) async {
    // A shared seller-ingest key is enough for the local/on-prem partner
    // backend. When it is absent, fall back to the Firebase ID token so the
    // production topology can authenticate the seller directly.
    final String apiKey = ApiConfig.deliveryPartnerApiKey;
    String? token;
    if (apiKey.isEmpty) {
      try {
        token = await _idTokenProvider();
      } catch (error) {
        debugPrint('[DeliveryPartnerApi] could not read auth token: $error');
        throw const DeliveryPartnerException(
          'Could not read your sign-in token. Please sign in again.',
          code: 'UNAUTHENTICATED',
        );
      }
      if (token == null || token.trim().isEmpty) {
        throw const DeliveryPartnerException(
          'Please sign in again before confirming this order.',
          statusCode: 401,
          code: 'UNAUTHENTICATED',
        );
      }
    }

    return <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null && token.trim().isNotEmpty)
        'Authorization': 'Bearer ${token.trim()}',
      if (apiKey.isNotEmpty) 'X-Seller-Api-Key': apiKey,
      if (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        'Idempotency-Key': idempotencyKey.trim(),
    };
  }

  DeliveryPartnerException _errorFromResponse(
    int statusCode,
    Map<String, dynamic> body,
  ) {
    final Object? error = body['error'];
    final Map<String, dynamic> details = error is Map
        ? Map<String, dynamic>.from(error)
        : body;

    final String code = (details['code'] ?? 'HTTP_$statusCode')
        .toString()
        .trim();
    final String message =
        (details['message'] ?? body['message'] ?? body['msg'] ?? '')
            .toString()
            .trim();
    final bool retryable =
        statusCode == 408 || statusCode == 429 || statusCode >= 500;

    return DeliveryPartnerException(
      message.isEmpty
          ? 'The delivery partner could not accept this order '
                '(HTTP $statusCode).'
          : message,
      statusCode: statusCode,
      code: code,
      details: details['details'],
      retryable: retryable,
    );
  }

  void close() => _client.close();

  static Map<String, dynamic> _decodeObject(String body) {
    if (body.trim().isEmpty) return <String, dynamic>{};
    try {
      final Object? decoded = jsonDecode(body);
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static String _firstString(Map<String, dynamic> json, List<String> keys) {
    for (final String key in keys) {
      final Object? value = json[key];
      if (value == null) continue;
      final String text = value.toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }
}
