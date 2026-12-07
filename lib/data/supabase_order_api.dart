import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../services/auth_flow.dart';
import 'api_config.dart';
import 'api_error.dart';
import 'order_store.dart';
import 'session_store.dart';

class SupabaseOrderApi {
  SupabaseOrderApi({
    http.Client? client,
    String? supabaseUrl,
    String? anonKey,
  }) : _client = client ?? http.Client(),
       _supabaseUrl = _trimSlash(supabaseUrl ?? ApiConfig.supabaseUrl),
       _anonKey = (anonKey ?? ApiConfig.supabaseAnonKey).trim();

  final http.Client _client;
  final String _supabaseUrl;
  final String _anonKey;

  String? _userId;

  void setUserId(String? userId) => _userId = userId?.trim();

  Future<List<Order>> fetchOrders() async {
    _ensureConfigured();
    _ensureSignedIn();
    final Uri uri = Uri.parse('$_supabaseUrl/rest/v1/orders').replace(
      queryParameters: <String, String>{
        'select': '*,order_items(*)',
        'or': ?_sellerScope,
        'order': 'created_at.desc',
      },
    );
    final http.Response response = await _client.get(uri, headers: _readHeaders);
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
        orders.add(order);
      }
    }
    return orders;
  }

  Future<Order?> fetchOrderById(String orderId) async {
    _ensureConfigured();
    _ensureSignedIn();
    final Uri uri = Uri.parse('$_supabaseUrl/rest/v1/orders').replace(
      queryParameters: <String, String>{
        'select': '*,order_items(*)',
        'order_id': 'eq.$orderId',
        'or': ?_sellerScope,
        'limit': '1',
      },
    );
    final http.Response response = await _client.get(uri, headers: _readHeaders);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        apiErrorMessage(response, 'Could not load order.'),
        statusCode: response.statusCode,
      );
    }
    final Object? decoded = _decode(response.body);
    if (decoded is List && decoded.isNotEmpty && decoded.first is Map<String, dynamic>) {
      return _orderFromJson(decoded.first as Map<String, dynamic>);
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
    _ensureSignedIn();

    final String now = DateTime.now().toUtc().toIso8601String();
    final String orderId = '#NX${DateTime.now().millisecondsSinceEpoch.remainder(100000)}';

    final Map<String, dynamic> orderBody = <String, dynamic>{
      'order_id': orderId,
      'buyer_id': buyerId,
      'seller_id': _userId,
      'total_amount': subtotal + deliveryCharges,
      'delivery_charges': deliveryCharges,
      'status': OrderStatus.pending.value,
      'pickup_type': pickupType.value,
      'expected_pickup_date': expectedPickupDate?.toUtc().toIso8601String().split('T').first,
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
    // `orders.id` is a UUID in the live schema and order_items.order_id is a
    // foreign key to it, so the raw value must be reused verbatim.
    final Object? createdId = decoded is List && decoded.isNotEmpty
        ? (decoded.first as Map<String, dynamic>)['id']
        : null;

    for (final OrderItem item in items) {
      final Map<String, dynamic> itemBody = <String, dynamic>{
        'order_id': createdId ?? orderId,
        'product_id': item.productId,
        'quantity': item.quantity,
        'unit': item.unit,
        'rate': item.rate,
        'total_price': item.totalPrice,
        'product_name': item.productName,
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
    return created ?? Order(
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
  Future<Order> updateOrderStatus({
    required Object orderId,
    required OrderStatus status,
  }) async {
    _ensureConfigured();
    _ensureSignedIn();

    final String backendOrderId = orderId.toString();
    final Map<String, dynamic> body = <String, dynamic>{
      'status': status.value,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    final http.Response response = await _client.patch(
      Uri.parse('$_supabaseUrl/rest/v1/orders').replace(
        queryParameters: <String, String>{
          'order_id': 'eq.$backendOrderId',
          ..._sellerQuery,
        },
      ),
      headers: _writeHeaders,
      body: jsonEncode(body),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        apiErrorMessage(response, 'Could not update order status.'),
        statusCode: response.statusCode,
      );
    }

    final Object? decoded = _decode(response.body);
    if (decoded is List && decoded.isNotEmpty && decoded.first is Map<String, dynamic>) {
      return _orderFromJson(decoded.first as Map<String, dynamic>);
    }
    throw const ApiException('Failed to update order status.');
  }

  Future<Order> confirmOrderPickup({
    required Object orderId,
    required double amount,
  }) async {
    _ensureConfigured();
    _ensureSignedIn();

    final Order updated = await updateOrderStatus(orderId: orderId, status: OrderStatus.confirmed);

    final http.Response response = await _client.post(
      Uri.parse('$_supabaseUrl/rest/v1/seller_transactions'),
      headers: _writeHeaders,
      body: jsonEncode(<String, dynamic>{
        'user_id': _userId,
        'type': 'credit',
        'amount': amount,
        'title': 'Order ${updated.orderId} confirmed',
        'order_id': updated.orderId,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint('Failed to record transaction: ${response.body}');
    }

    return updated;
  }

  Future<void> deleteOrder(Object orderId) async {
    _ensureConfigured();
    _ensureSignedIn();

    final String backendOrderId = orderId.toString();
    final http.Response response = await _client.delete(
      Uri.parse('$_supabaseUrl/rest/v1/orders').replace(
        queryParameters: <String, String>{
          'order_id': 'eq.$backendOrderId',
          ..._sellerQuery,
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

  /// One parser for every orders response, so `delivered_at` can never be
  /// dropped by a second copy that lags behind the model (BUG-002).
  Order _orderFromJson(Map<String, dynamic> json) => Order.fromJson(json);

  void _ensureConfigured() {
    if (_supabaseUrl.isEmpty || _anonKey.isEmpty) {
      throw const ApiException('Supabase is not configured.');
    }
  }

  /// A PostgREST `or` filter that returns the seller's own orders and, while
  /// the buyer backend has no seller mapping, rows with an empty/null
  /// `seller_id`. Without this, buyer-created orders are invisible to the
  /// Seller app even though both apps share the same database.
  String? get _sellerScope {
    final String uid = (_userId ?? '').trim();
    if (!ApiConfig.includeUnassignedOrders) {
      return uid.isEmpty ? null : '(seller_id.eq.$uid)';
    }
    final List<String> parts = <String>[
      if (uid.isNotEmpty) 'seller_id.eq.$uid',
      'seller_id.is.null',
      'seller_id.eq.',
    ];
    return '(${parts.join(',')})';
  }

  /// Limit writes to the same scope reads use. Unassigned buyer orders must
  /// stay writable: a `seller_id=eq.<uid>` filter would return zero rows for
  /// them and the status update would silently fail.
  Map<String, String> get _sellerQuery {
    final String? scope = _sellerScope;
    if (scope == null) return const <String, String>{};
    return <String, String>{'or': scope};
  }

  void _ensureSignedIn() {
    if (_userId == null || _userId!.trim().isEmpty) {
      final String? firebaseUid = AuthFlow.instance.firebaseUid;
      _userId = (firebaseUid == null || firebaseUid.trim().isEmpty)
          ? SessionStore.instance.uid.trim()
          : firebaseUid.trim();
    }
    if ((_userId == null || _userId!.trim().isEmpty) &&
        !ApiConfig.includeUnassignedOrders) {
      throw const ApiException(
        'You must be signed in to access orders. '
        'Please complete phone OTP login and try again.',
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