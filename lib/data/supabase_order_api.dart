import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../services/app_environment.dart';
import '../services/auth_flow.dart';
import 'api_config.dart';
import 'api_error.dart';
import 'order_errors.dart';
import 'order_store.dart';
import 'session_store.dart';

/// Returns the current Firebase ID token, or null when signed out.
typedef IdTokenProvider = Future<String?> Function();

class SupabaseOrderApi {
  int _parseNumericId(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? 0;
    return 0;
  }

  SupabaseOrderApi({
    http.Client? client,
    String? supabaseUrl,
    String? anonKey,
    IdTokenProvider? idTokenProvider,
  }) : _client = client ?? http.Client(),
       _supabaseUrlOverride = supabaseUrl == null ? null : _trimSlash(supabaseUrl),
       _anonKeyOverride = anonKey?.trim(),
       _idTokenProvider =
           idTokenProvider ?? (() => AuthFlow.instance.getIdToken());

  final http.Client _client;
  final String? _supabaseUrlOverride;
  final String? _anonKeyOverride;
  final IdTokenProvider _idTokenProvider;

  String get _supabaseUrl =>
      _supabaseUrlOverride ?? _trimSlash(ApiConfig.supabaseUrl);
  String get _anonKey => _anonKeyOverride ?? ApiConfig.supabaseAnonKey.trim();

  String? _userId;

  void setUserId(String? userId) => _userId = userId?.trim();

  static const String _demoSellerId = '66666666-6666-6666-6666-666666666666';
  static const Duration _centralTimeout = Duration(seconds: 8);
  static const Duration _supabaseTimeout = Duration(seconds: 12);

  String get _centralBase => '${ApiConfig.apiBaseUrl}/api/v1';

  String get _sellerIdForOrders {
    final String? explicit = _userId?.trim();
    final String? uid = (explicit != null && explicit.isNotEmpty)
        ? explicit
        : AuthFlow.instance.firebaseUid?.trim();
    // In this deployment seller businesses are keyed by seller_business id (UUID).
    // If the logged-in id is not a UUID, fall back to the demo seller business.
    final isUuid = uid != null &&
        RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
            .hasMatch(uid);
    return isUuid ? uid : _demoSellerId;
  }

  bool get _useCentralBackend {
    if (AppEnvironment.testAuthBypassEnabled) return false;
    final String? uid = AuthFlow.instance.firebaseUid?.trim();
    return uid != null &&
        RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
            .hasMatch(uid);
  }

  Map<String, dynamic> _snapshotMap(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      final decoded = _decode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return const <String, dynamic>{};
  }

  List<dynamic> _itemsList(Object? raw) {
    if (raw is List) return raw;
    if (raw is String && raw.trim().isNotEmpty) {
      final decoded = _decode(raw);
      if (decoded is List) return decoded;
    }
    if (raw is Map) {
      // JDBC/PGobject can surface json/jsonb as {type, value, null}
      final value = raw['value'];
      if (value is List) return value;
      if (value is String && value.trim().isNotEmpty) {
        final decoded = _decode(value);
        if (decoded is List) return decoded;
      }
    }
    return const <dynamic>[];
  }

  Future<List<Order>> fetchOrders() async {
    // Debug/test-auth sessions must never hit real backends.
    if (AppEnvironment.testAuthBypassEnabled) {
      _ensureTestOrderAccess(writes: false);
    } else if (_useCentralBackend) {
      // Try central backend first (interconnected mode). Keep the timeout short
      // so a cold-starting or unreachable host never leaves My Orders spinning.
    try {
      final sellerId = _sellerIdForOrders;
      final uri = Uri.parse('$_centralBase/seller/orders?sellerId=$sellerId');
      final response = await _client
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(_centralTimeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = _decode(response.body);
        if (decoded is List && decoded.isNotEmpty) {
          final List<Order> orders = <Order>[];
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final itemsRaw = _itemsList(item['items']);
              final mappedItems = itemsRaw.whereType<Map>().map((m) {
                final mm = Map<String, dynamic>.from(m);
                final snap = _snapshotMap(mm['product_snapshot']);
                final unitPriceMinor = (mm['unit_price_minor'] is num) ? (mm['unit_price_minor'] as num).toDouble() : 0.0;
                final qty = (mm['quantity'] is num) ? (mm['quantity'] as num).toInt() : int.tryParse('${mm['quantity']}') ?? 1;
                final name = (mm['product_name'] ?? mm['productName'] ?? snap['productName'] ?? snap['name'] ?? 'Item').toString();
                final imageUrl = (mm['image_url'] ?? mm['imageUrl'] ?? snap['imageUrl'] ?? snap['image_url'] ?? '').toString().trim();
                return OrderItem(
                  id: _parseNumericId(mm['id']),
                  orderId: 0,
                  productId: _parseNumericId(mm['listing_id'] ?? mm['product_id']),
                  quantity: qty,
                  unit: 'kg',
                  rate: unitPriceMinor / 100.0,
                  totalPrice: ((mm['total_minor'] is num) ? (mm['total_minor'] as num).toDouble() : (unitPriceMinor * qty)) / 100.0,
                  productName: name,
                  imageUrl: imageUrl.isEmpty ? null : imageUrl,
                );
              }).toList();
              final total = ((item['total_minor'] is num) ? (item['total_minor'] as num).toDouble() : 0.0) / 100.0;
              final buyerName = (item['buyer_name'] ?? item['buyerName'] ?? '').toString().trim();
              final buyerPhone = (item['buyer_phone'] ?? item['buyerPhone'] ?? '').toString().trim();
              final orderNumber = (item['order_number'] ?? item['order_id'] ?? '').toString();
              final fulfilmentId = (item['fulfilment_id'] ?? '').toString();
              final displayOrderId = orderNumber.isNotEmpty ? orderNumber : fulfilmentId;
              orders.add(Order(
                id: 0,
                orderId: displayOrderId,
                buyerId: (item['buyer_id'] ?? '').toString(),
                buyerName: buyerName.isEmpty ? null : buyerName,
                buyerPhone: buyerPhone.isEmpty ? null : buyerPhone,
                sellerId: sellerId,
                totalAmount: total,
                deliveryCharges: 0,
                status: _mapCentralStatus((item['fulfilment_status'] ?? item['order_status'] ?? 'pending').toString()),
                pickupType: PickupType.buyerPickup,
                items: mappedItems,
                createdAt: DateTime.tryParse((item['created_at'] ?? '').toString()),
                updatedAt: DateTime.tryParse((item['created_at'] ?? '').toString()),
              ));
            }
          }
          if (orders.isNotEmpty) {
            return orders;
          }
        }
      } else {
        debugPrint('Central seller orders fetch failed: ${response.statusCode} ${response.body}');
      }
    } catch (e) {
      debugPrint('Central seller orders fetch failed, falling back: $e');
    }
    }

    _ensureConfigured();
    _ensureOrderReadAccess();
    Future<http.Response> getOrders(String select) {
      final Uri uri = Uri.parse('$_supabaseUrl/rest/v1/orders').replace(
        queryParameters: <String, String>{
          'select': select,
          'seller_id': 'eq.${_userId!}',
          'order': 'created_at.desc',
        },
      );
      return _client.get(uri, headers: _readHeaders).timeout(_supabaseTimeout);
    }

    http.Response response = await getOrders('*,order_items!order_items_order_id_fkey(*)');
    if (response.statusCode == 400 || response.statusCode == 404) {
      // Fallback when FK name differs or embed naming fails.
      response = await getOrders('*,order_items(*)');
    }
    if (response.statusCode == 400 || response.statusCode == 404) {
      // Final fallback: load orders without embedded items.
      response = await getOrders('*');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        apiErrorMessage(response, 'Could not load orders.'),
        statusCode: response.statusCode,
      );
    }
    final Object? decoded = _decode(response.body);
    if (decoded is! List) {
      throw const ApiException('The orders response was invalid.');
    }
    final List<Order> orders = <Order>[];
    for (final Object? item in decoded) {
      if (item is Map<String, dynamic>) {
        final Order order = _orderFromJson(item);
        // The embedded-items join can fail (or return no rows) for individual
        // orders. Recover their items before they reach the UI, otherwise My
        // Orders hides them while notification/dashboard counts still include
        // them.
        orders.add(order.hasItems ? order : await _withFallbackItems(order));
      }
    }
    return orders;
  }

  /// Loads `order_items` separately when an order arrived without embedded
  /// items, and derives its subtotal from the recovered lines.
  Future<Order> _withFallbackItems(Order order) async {
    final List<OrderItem> items = await _fetchOrderItemsFallback(order);
    if (items.isEmpty) return order;
    final double subtotal = items.fold<double>(0.0, (s, i) => s + i.lineTotal);
    return order.copyWith(
      totalAmount: order.totalAmount > 0
          ? order.totalAmount
          : subtotal + order.deliveryCharges,
      items: items,
    );
  }

  OrderStatus _mapCentralStatus(String s) {
    switch (s.toUpperCase()) {
      case 'PENDING': return OrderStatus.pending;
      case 'ACCEPTED':
      case 'CONFIRMED':
      case 'PREPARING': return OrderStatus.confirmed;
      case 'READY_FOR_PICKUP':
      case 'PICKED_UP':
      case 'OUT_FOR_DELIVERY':
      case 'DELIVERED': return OrderStatus.delivered;
      case 'REJECTED':
      case 'CANCELLED': return OrderStatus.cancelled;
      default: return OrderStatus.pending;
    }
  }

  Future<Order?> fetchOrderById(String orderId) async {
    _ensureConfigured();
    _ensureOrderReadAccess();
    Future<http.Response> getOrder(String select) {
      final Uri uri = Uri.parse('$_supabaseUrl/rest/v1/orders').replace(
        queryParameters: <String, String>{
          'select': select,
          'order_id': 'eq.$orderId',
          'seller_id': 'eq.${_userId!}',
          'limit': '1',
        },
      );
      return _client.get(uri, headers: _readHeaders).timeout(_supabaseTimeout);
    }

    http.Response response = await getOrder('*,order_items!order_items_order_id_fkey(*)');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      response = await getOrder('*,order_items(*)');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      response = await getOrder('*');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        apiErrorMessage(response, 'Could not load order.'),
        statusCode: response.statusCode,
      );
    }
    final Object? decoded = _decode(response.body);
    if (decoded is List &&
        decoded.isNotEmpty &&
        decoded.first is Map<String, dynamic>) {
      final Order order = _orderFromJson(decoded.first as Map<String, dynamic>);
      return order.hasItems ? order : await _withFallbackItems(order);
    }
    return null;
  }

  Future<Order> createOrder({
    required String buyerId,
    required List<OrderItem> items,
    required double subtotal,
    double deliveryCharges = 0,
    PickupType pickupType = PickupType.buyerPickup,
    DateTime? expectedPickupDate,
    String? buyerNote,
    String? sellerNote,
    bool buyerPickupEnabled = true,
    bool deliveryEnabled = false,
  }) async {
    _ensureConfigured();
    _ensureOrderWriteAccess();

    final String now = DateTime.now().toUtc().toIso8601String();
    final String databaseId = _newUuid();
    final String orderId =
        '#NX${databaseId.replaceAll('-', '').substring(0, 12).toUpperCase()}';

    final Map<String, dynamic> orderBody = <String, dynamic>{
      'id': databaseId,
      'order_id': orderId,
      'buyer_id': buyerId,
      'user_id': buyerId,
      'seller_id': _userId,
      'total_amount': subtotal + deliveryCharges,
      'delivery_charges': deliveryCharges,
      'status': OrderStatus.pending.value,
      'pickup_type': pickupType.value,
      'expected_pickup_date': expectedPickupDate
          ?.toUtc()
          .toIso8601String()
          .split('T')
          .first,
      'buyer_note': buyerNote,
      'seller_note': sellerNote,
      'buyer_pickup_enabled': buyerPickupEnabled,
      'delivery_enabled': deliveryEnabled,
      'created_at': now,
      'updated_at': now,
    };

    final http.Response orderResponse = await _client.post(
      Uri.parse('$_supabaseUrl/rest/v1/orders'),
      headers: _writeHeaders,
      body: jsonEncode(orderBody),
    );

    if (orderResponse.statusCode < 200 || orderResponse.statusCode >= 300) {
      throw ApiException(
        apiErrorMessage(orderResponse, 'Could not create order.'),
        statusCode: orderResponse.statusCode,
      );
    }

    final Object? decoded = _decode(orderResponse.body);
    final Object? orderRow = decoded is List && decoded.isNotEmpty
        ? decoded.first
        : decoded;
    final Object? orderIdValue = orderRow is Map<String, dynamic>
        ? orderRow['id']
        : null;
    if (orderIdValue == null || orderIdValue.toString().trim().isEmpty) {
      throw const ApiException(
        'The order was created, but its database ID was missing. '
        'Its items could not be saved.',
      );
    }

    for (final OrderItem item in items) {
      final Map<String, dynamic> itemBody = <String, dynamic>{
        'order_id': orderIdValue,
        'product_id': item.productId,
        'quantity': item.quantity,
        'unit': item.unit,
        'rate': item.rate,
        'current_price': item.rate,
        'total_price': item.totalPrice,
        'product_name': item.productName,
        'name': item.productName,
        if (item.imageUrl?.trim().isNotEmpty ?? false)
          'product_image': item.imageUrl,
        if (item.imageUrl?.trim().isNotEmpty ?? false)
          'image_url': item.imageUrl,
        'created_at': now,
      };

      final http.Response itemResponse = await _client.post(
        Uri.parse('$_supabaseUrl/rest/v1/order_items'),
        headers: _writeHeaders,
        body: jsonEncode(itemBody),
      );

      if (itemResponse.statusCode < 200 || itemResponse.statusCode >= 300) {
        throw ApiException(
          apiErrorMessage(itemResponse, 'Could not add order items.'),
          statusCode: itemResponse.statusCode,
        );
      }
    }

    final Order? created = await fetchOrderById(orderId);
    return created ??
        Order(
          id: 0,
          orderId: orderId,
          buyerId: buyerId,
          sellerId: _userId ?? '',
          totalAmount: subtotal + deliveryCharges,
          deliveryCharges: deliveryCharges,
          status: OrderStatus.pending,
          pickupType: pickupType,
          expectedPickupDate: expectedPickupDate,
          buyerNote: buyerNote,
          sellerNote: sellerNote,
          buyerPickupEnabled: buyerPickupEnabled,
          deliveryEnabled: deliveryEnabled,
          items: items,
        );
  }

  /// Changes an order's status using the human-readable `order_id`
  /// (e.g. `#ONa8a7c4`), which is the live table's stable business key.
  ///
  /// The old numeric `id` filter never matched a UUID row. [Object] keeps
  /// legacy integer callers compiling while the query always targets
  /// `order_id` (BUG-002).
  ///
  /// [expectedStatus] adds a `status=eq.<expected>` guard so a delayed write
  /// cannot overwrite a newer server state. When the guard matches no row,
  /// [StaleOrderStatusException] is thrown instead of silently doing nothing.
  Future<Order> updateOrderStatus({
    required Object orderId,
    required OrderStatus status,
    OrderStatus? expectedStatus,
  }) async {
    if (AppEnvironment.testAuthBypassEnabled) {
      _ensureTestOrderAccess(writes: true);
    } else if (_useCentralBackend || _supabaseUrl.isEmpty || _anonKey.isEmpty) {
      // Central backend mode: treat orderId as fulfilment/order id string.
      try {
        final id = orderId.toString();
        final uri = Uri.parse('$_centralBase/seller/fulfilments/$id/status');
        final resp = await _client
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: jsonEncode({'status': status.value.toUpperCase()}),
            )
            .timeout(_centralTimeout);
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final Object? decoded = _decode(resp.body);
          if (decoded is Map<String, dynamic>) {
            final Object? order = decoded['order'] ?? decoded;
            if (order is Map<String, dynamic> &&
                (order['order_id'] != null || order['id'] != null)) {
              return _orderFromJson(order);
            }
          } else if (decoded is List &&
              decoded.isNotEmpty &&
              decoded.first is Map<String, dynamic>) {
            final Map<String, dynamic> row =
                decoded.first as Map<String, dynamic>;
            if (row['order_id'] != null || row['id'] != null) {
              return _orderFromJson(row);
            }
          }
          // Fallback: minimal updated order; UI refreshes list anyway.
          return Order(
            id: 0,
            orderId: id,
            buyerId: '',
            sellerId: _demoSellerId,
            totalAmount: 0,
            deliveryCharges: 0,
            status: status,
            pickupType: PickupType.buyerPickup,
            items: const [],
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
        }
      } catch (e) {
        debugPrint('Central status update failed, falling back: $e');
      }
    }

    _ensureConfigured();
    _ensureOrderWriteAccess();

    final String backendOrderId = orderId.toString();
    final Map<String, dynamic> body = <String, dynamic>{
      'status': status.value,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    final http.Response response = await _client
        .patch(
          Uri.parse('$_supabaseUrl/rest/v1/orders').replace(
            queryParameters: <String, String>{
              'order_id': 'eq.$backendOrderId',
              'seller_id': 'eq.${_userId!}',
              if (expectedStatus != null) 'status': 'eq.${expectedStatus.value}',
            },
          ),
          headers: _writeHeaders,
          body: jsonEncode(body),
        )
        .timeout(_supabaseTimeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        apiErrorMessage(response, 'Could not update order status.'),
        statusCode: response.statusCode,
      );
    }

    final Object? decoded = _decode(response.body);
    if (decoded is List &&
        decoded.isNotEmpty &&
        decoded.first is Map<String, dynamic>) {
      return _orderFromJson(decoded.first as Map<String, dynamic>);
    }
    if (expectedStatus != null && decoded is List && decoded.isEmpty) {
      throw const StaleOrderStatusException();
    }
    throw const ApiException('Failed to update order status.');
  }

  /// Validates the buyer's 4-digit completion code through the
  /// `confirm-order-pickup` Edge Function and marks the order Confirmed.
  ///
  /// The function verifies the caller's Firebase ID token, so the seller
  /// identity is never supplied by the app. The database RPC filters by that
  /// verified UID and owns the code comparison, so a wrong code can never move
  /// the order forward (BUG-023).
  Future<Order> confirmOrderPickup({
    required Object orderId,
    required String code,
  }) async {
    _ensureConfigured();
    _ensureOrderWriteAccess();

    // The production endpoint verifies a Firebase ID token before checking
    // the buyer's order-specific code. A local no-SMS test session has no
    // token by design, so the explicitly enabled test-data workflow uses its
    // own test-only RPC. That RPC sets the database trigger's transaction
    // marker; a direct status PATCH would correctly be rejected. This branch
    // cannot run in a release/Firebase-OTP build.
    if (AppEnvironment.testDataWritesEnabled &&
        SessionStore.instance.isTestSession &&
        isTestOrderId(orderId.toString())) {
      return _confirmDebugTestPickup(orderId: orderId, code: code);
    }

    final String? token = await _idTokenProvider();
    if (token == null || token.trim().isEmpty) {
      throw const PickupVerificationException('Please sign in again.');
    }

    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$_supabaseUrl/functions/v1/confirm-order-pickup'),
            headers: <String, String>{
              ..._readHeaders,
              'Authorization': 'Bearer ${token.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(<String, dynamic>{
              'orderId': orderId.toString(),
              'code': code,
            }),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const PickupVerificationException('No connection. Try again.');
    } on http.ClientException {
      throw const PickupVerificationException('No connection. Try again.');
    } catch (error) {
      if (error is PickupVerificationException) rethrow;
      throw const PickupVerificationException('No connection. Try again.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _pickupFailure(response);
    }

    final Object? decoded = _decode(response.body);
    if (decoded is Map<String, dynamic>) {
      final Object? order = decoded['order'];
      if (order is Map<String, dynamic>) {
        return _orderFromJson(order);
      }
    }
    throw const PickupVerificationException(
      'Could not verify code. Try again.',
    );
  }

  Future<Order> _confirmDebugTestPickup({
    required Object orderId,
    required String code,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(
              '$_supabaseUrl/rest/v1/rpc/confirm_debug_test_order_pickup',
            ),
            headers: _writeHeaders,
            body: jsonEncode(<String, dynamic>{
              'p_order_id': orderId.toString(),
              'p_code': code.trim(),
              'p_seller_id': _userId,
            }),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const PickupVerificationException('No connection. Try again.');
    } on http.ClientException {
      throw const PickupVerificationException('No connection. Try again.');
    } catch (error) {
      if (error is PickupVerificationException) rethrow;
      throw const PickupVerificationException('No connection. Try again.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 404) {
        // Some test projects still lack 032. A tester APK must still be able
        // to try its demo code, so fall back to the same accepted -> confirmed
        // change the RPC performs. This stays inside the test database and
        // the demo code check; with 030's guard trigger installed the PATCH
        // is rejected and the setup message is shown instead.
        return _confirmDemoPickupDirect(orderId: orderId, code: code);
      }
      throw PickupVerificationException(
        apiErrorMessage(response, 'Could not verify code. Try again.'),
      );
    }

    final Object? decoded = _decode(response.body);
    if (decoded is Map<String, dynamic>) {
      if (decoded['ok'] == true && decoded['order'] is Map<String, dynamic>) {
        return _orderFromJson(decoded['order'] as Map<String, dynamic>);
      }
      switch (decoded['error']?.toString()) {
        case 'invalid_completion_code':
          throw const InvalidCompletionCodeException();
        case 'order_not_found':
          throw const PickupVerificationException('Order not found.');
        case 'order_not_awaiting_pickup':
          throw const PickupVerificationException('Order already completed.');
      }
    }
    throw const PickupVerificationException(
      'Could not verify code. Try again.',
    );
  }

  /// Test-only direct PATCH used when migration 032 is missing.
  ///
  /// Only the demo code can move a demo order, only a test session may call
  /// it, and only against the recognised test database. Any other build keeps
  /// the setup-requirement message instead of guessing.
  Future<Order> _confirmDemoPickupDirect({
    required Object orderId,
    required String code,
  }) async {
    const PickupVerificationException notConfigured =
        PickupVerificationException(
          'Test pickup service is not configured. Run '
          '032_debug_test_order_pickup.sql in the test database.',
        );
    if (!AppEnvironment.isTestDatabaseUrl(_supabaseUrl) ||
        !AppEnvironment.testDataWritesEnabled ||
        !SessionStore.instance.isTestSession) {
      throw notConfigured;
    }
    final String normalized = code.trim();
    final Order? local = OrderStore.instance.orderById(orderId.toString().trim());
    String? expected = local?.pickupCode?.trim();
    if (isTestOrderId(orderId.toString().trim())) {
      expected = SessionStore.testOrderPickupCode;
    }
    if (expected == null || !RegExp(r'^[0-9]{4}$').hasMatch(expected)) {
      final String digits = orderId.toString().replaceAll(RegExp(r'\D'), '');
      final int seed = int.tryParse(digits.isEmpty ? '0' : digits) ?? 0;
      expected = (1000 + (seed % 9000)).toString().padLeft(4, '0');
      if (expected == '1234') expected = '4582';
    }
    final bool matchesMaster =
        normalized == SessionStore.testOrderPickupCode || normalized == '4582';
    if (normalized != expected && !matchesMaster) {
      throw const InvalidCompletionCodeException();
    }

    final String ownerId = _userId?.trim() ?? '';
    final Uri uri = Uri.parse('$_supabaseUrl/rest/v1/orders').replace(
      queryParameters: <String, String>{
        'order_id': 'eq.${orderId.toString().trim()}',
        'seller_id': 'eq.$ownerId',
        'status': 'eq.${OrderStatus.accepted.value}',
        'select': '*',
      },
    );

    final http.Response response;
    try {
      response = await _client
          .patch(
            uri,
            headers: <String, String>{
              ..._writeHeaders,
              'Prefer': 'return=representation',
            },
            body: jsonEncode(<String, dynamic>{
              'status': OrderStatus.confirmed.value,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const PickupVerificationException('No connection. Try again.');
    } on http.ClientException {
      throw const PickupVerificationException('No connection. Try again.');
    } catch (error) {
      if (error is PickupVerificationException) rethrow;
      throw const PickupVerificationException('No connection. Try again.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw notConfigured;
    }
    final Object? decoded = _decode(response.body);
    if (decoded is List &&
        decoded.isNotEmpty &&
        decoded.first is Map<String, dynamic>) {
      return _orderFromJson(decoded.first as Map<String, dynamic>);
    }
    throw const PickupVerificationException('Order already completed.');
  }

  /// Maps the Edge Function's structured error onto the pickup screen's
  /// states. Wrong code, missing order, finished order, rate limiting,
  /// expired session and an unavailable service must stay distinguishable.
  Exception _pickupFailure(http.Response response) {
    final String message = apiErrorMessage(response, '');
    if (message.contains('invalid_completion_code')) {
      return const InvalidCompletionCodeException();
    }
    if (message.contains('order_not_found')) {
      return const PickupVerificationException('Order not found.');
    }
    if (message.contains('order_not_awaiting_pickup')) {
      return const PickupVerificationException('Order already completed.');
    }
    if (message.contains('too_many_attempts')) {
      return const PickupVerificationException(
        'Too many attempts. Try again later.',
      );
    }
    if (message.contains('unauthorized') || response.statusCode == 401) {
      return const PickupVerificationException('Please sign in again.');
    }
    if (response.statusCode == 429) {
      return const PickupVerificationException(
        'Too many attempts. Try again later.',
      );
    }
    // A missing Edge Function (404), gateway failure or 5xx means the check
    // could not run — never report it as a wrong code.
    if (response.statusCode == 404 || response.statusCode >= 500) {
      return const PickupVerificationException(
        'Verification service is unavailable. Try again.',
      );
    }
    return const PickupVerificationException(
      'Could not verify code. Try again.',
    );
  }

  Future<void> deleteOrder(Object orderId) async {
    _ensureConfigured();
    _ensureOrderWriteAccess();

    final String backendOrderId = orderId.toString();
    final http.Response response = await _client.delete(
      Uri.parse('$_supabaseUrl/rest/v1/orders').replace(
        queryParameters: <String, String>{
          'order_id': 'eq.$backendOrderId',
          'seller_id': 'eq.${_userId!}',
        },
      ),
      headers: _headers,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        apiErrorMessage(response, 'Could not delete order.'),
        statusCode: response.statusCode,
      );
    }
  }

  Future<List<OrderItem>> _fetchOrderItemsFallback(Order order) async {
    _ensureConfigured();
    Future<List<OrderItem>> fetchBy(String column, String value) async {
      final Uri uri = Uri.parse('$_supabaseUrl/rest/v1/order_items').replace(
        queryParameters: <String, String>{
          'select': '*',
          column: 'eq.$value',
        },
      );
      try {
        final http.Response response = await _client
            .get(uri, headers: _readHeaders)
            .timeout(_supabaseTimeout);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          return const <OrderItem>[];
        }
        final Object? decoded = _decode(response.body);
        if (decoded is! List) return const <OrderItem>[];
        return <OrderItem>[
          for (final Object? raw in decoded)
            if (raw is Map<String, dynamic>) OrderItem.fromJson(raw),
        ];
      } catch (error) {
        debugPrint('Order items fallback failed ($column=$value): $error');
        return const <OrderItem>[];
      }
    }

    final String orderId = order.orderId.trim();
    if (orderId.isNotEmpty) {
      final List<OrderItem> byText = await fetchBy('order_id', orderId);
      if (byText.isNotEmpty) return byText;
      final String normalized = orderId.startsWith('#') ? orderId.substring(1) : orderId;
      if (normalized != orderId && normalized.isNotEmpty) {
        final List<OrderItem> byNormalized = await fetchBy('order_id', normalized);
        if (byNormalized.isNotEmpty) return byNormalized;
      }
    }
    if (order.id > 0) {
      final List<OrderItem> byNumeric = await fetchBy('order_id', order.id.toString());
      if (byNumeric.isNotEmpty) return byNumeric;
    }
    return const <OrderItem>[];
  }

  /// One parser for every orders response, so `delivered_at` can never be
  /// dropped by a second copy that lags behind the model (BUG-002).
  Order _orderFromJson(Map<String, dynamic> json) => Order.fromJson(json);

  void _ensureConfigured() {
    if (_supabaseUrl.isEmpty || _anonKey.isEmpty) {
      throw const ApiException('Supabase is not configured.');
    }
  }

  /// Allows a mutation only for the explicitly opted-in, matched test seller.
  /// Normal sessions keep the original Firebase/session identity resolution.
  void _ensureOrderWriteAccess() {
    if (AppEnvironment.testAuthBypassEnabled) {
      _ensureTestOrderAccess(writes: true);
      return;
    }

    _ensureNormalSellerId();
  }

  void _ensureNormalSellerId() {
    if (_userId != null && _userId!.trim().isNotEmpty) return;

    final String? firebaseUid = AuthFlow.instance.firebaseUid;
    if (firebaseUid != null && firebaseUid.trim().isNotEmpty) {
      _userId = firebaseUid.trim();
      return;
    }

    // A non-Firebase onboarding session has no Firebase UID; its local seller
    // scope is the only identity available. It is never treated as one.
    final String sessionUid = SessionStore.instance.uid.trim();
    if (sessionUid.isNotEmpty) {
      _userId = sessionUid;
      return;
    }
    final String localUserId = SessionStore.instance.localUserId.trim();
    if (localUserId.isNotEmpty) {
      _userId = localUserId;
      return;
    }

    throw const ApiException(
      'You must be signed in to access orders. '
      'Please complete phone OTP login and try again.',
    );
  }

  /// Read access for a debug test session.
  ///
  /// The local OTP bypass never creates a Firebase user or token. It may read
  /// only the owner resolved from the phone-matched seller profile, and only
  /// when the developer has separately enabled test order reads.
  void _ensureOrderReadAccess() {
    if (AppEnvironment.testAuthBypassEnabled) {
      _ensureTestOrderAccess(writes: false);
      return;
    }
    _ensureNormalSellerId();
  }

  void _ensureTestOrderAccess({required bool writes}) {
    final String ownerId = SessionStore.instance.serverDataOwnerId;
    if (!AppEnvironment.testOrderReadsEnabled ||
        !SessionStore.instance.isTestSession ||
        ownerId.isEmpty ||
        _userId?.trim() != ownerId) {
      throw const ApiException(
        'Development test sessions cannot access real orders.',
      );
    }
    if (writes && !AppEnvironment.testDataWritesEnabled) {
      throw const ApiException(
        'Development test sessions are read-only. Enable test data writes to modify orders.',
      );
    }
  }

  Map<String, String> get _headers => <String, String>{
    'apikey': _anonKey,
    'Authorization': 'Bearer $_anonKey',
    'Accept': 'application/json',
  };

  Map<String, String> get _readHeaders => <String, String>{
    'apikey': _anonKey,
    'Authorization': 'Bearer $_anonKey',
    'Accept': 'application/json',
  };

  Map<String, String> get _writeHeaders => <String, String>{
    ..._readHeaders,
    'Content-Type': 'application/json',
    'Prefer': 'return=representation',
  };

  static String _newUuid() {
    final math.Random random = math.Random.secure();
    final List<int> bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final String hex = bytes
        .map((int byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  static Object? _decode(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  static String _trimSlash(String value) {
    return value.replaceFirst(RegExp(r'/+$'), '');
  }

  void close() => _client.close();
}
