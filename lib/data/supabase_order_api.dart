import 'dart:convert';
import 'package:http/http.dart' as http;
import '../services/auth_flow.dart';
import 'api_config.dart';
import 'api_error.dart';
import 'order_errors.dart';
import 'order_store.dart';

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
        'seller_id': 'eq.${_userId!}',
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
        'seller_id': 'eq.${_userId!}',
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
    final int orderIdValue = decoded is List && decoded.isNotEmpty
        ? _parseNumericId((decoded.first as Map<String, dynamic>)['id'])
        : 0;

    for (final OrderItem item in items) {
      final Map<String, dynamic> itemBody = <String, dynamic>{
        'order_id': orderIdValue,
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
  ///
  /// [expectedStatus] adds a `status=eq.<expected>` guard so a delayed write
  /// cannot overwrite a newer server state. When the guard matches no row,
  /// [StaleOrderStatusException] is thrown instead of silently doing nothing.
  Future<Order> updateOrderStatus({
    required Object orderId,
    required OrderStatus status,
    OrderStatus? expectedStatus,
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
          'seller_id': 'eq.${_userId!}',
          if (expectedStatus != null)
            'status': 'eq.${expectedStatus.value}',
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
    if (expectedStatus != null && decoded is List && decoded.isEmpty) {
      throw const StaleOrderStatusException();
    }
    throw const ApiException('Failed to update order status.');
  }

  /// Validates the buyer's 4-digit completion code and marks the order
  /// Confirmed in one server-side transaction.
  ///
  /// Requires `seller-backend/db/030_order_completion_code.sql`. The RPC
  /// owns the code comparison, so the seller app never has to receive or
  /// store the buyer's code (BUG-023).
  Future<Order> confirmOrderPickup({
    required Object orderId,
    required String code,
  }) async {
    _ensureConfigured();
    _ensureSignedIn();

    final http.Response response = await _client.post(
      Uri.parse('$_supabaseUrl/rest/v1/rpc/confirm_order_pickup'),
      headers: _writeHeaders,
      body: jsonEncode(<String, dynamic>{
        'p_order_id': orderId.toString(),
        'p_code': code,
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _pickupFailure(response);
    }

    final Object? decoded = _decode(response.body);
    // `RETURNS public.orders` normally comes back as one object, but accept
    // the one-element array shape PostgREST can use for set-returning calls.
    if (decoded is Map<String, dynamic>) {
      return _orderFromJson(decoded);
    }
    if (decoded is List &&
        decoded.isNotEmpty &&
        decoded.first is Map<String, dynamic>) {
      return _orderFromJson(decoded.first as Map<String, dynamic>);
    }
    throw const PickupVerificationException(
      'Could not verify code. Try again.',
    );
  }

  /// Maps the RPC's named exceptions onto the pickup screen's two error
  /// states: a wrong code vs. everything else.
  Exception _pickupFailure(http.Response response) {
    final String message = apiErrorMessage(
      response,
      'Could not verify code. Try again.',
    );
    if (message.contains('invalid_completion_code')) {
      return const InvalidCompletionCodeException();
    }
    if (message.contains('order_not_found')) {
      return const PickupVerificationException('Order not found.');
    }
    if (message.contains('order_not_awaiting_pickup')) {
      return const PickupVerificationException('Order already completed.');
    }
    return const PickupVerificationException(
      'Could not verify code. Try again.',
    );
  }

  Future<void> deleteOrder(Object orderId) async {
    _ensureConfigured();
    _ensureSignedIn();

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

  /// One parser for every orders response, so `delivered_at` can never be
  /// dropped by a second copy that lags behind the model (BUG-002).
  Order _orderFromJson(Map<String, dynamic> json) => Order.fromJson(json);

  void _ensureConfigured() {
    if (_supabaseUrl.isEmpty || _anonKey.isEmpty) {
      throw const ApiException('Supabase is not configured.');
    }
  }

  void _ensureSignedIn() {
    if ((_userId == null || _userId!.trim().isEmpty) &&
        (AuthFlow.instance.firebaseUid == null ||
            AuthFlow.instance.firebaseUid!.trim().isEmpty)) {
      throw const ApiException(
        'You must be signed in to access orders. '
        'Please complete phone OTP login and try again.',
      );
    }
    if (_userId == null || _userId!.trim().isEmpty) {
      _userId = AuthFlow.instance.firebaseUid?.trim();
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

  /// Live ids are UUID strings; local fixtures use integers. Either shape
  /// must parse without throwing (BUG-002).
  static int _parseNumericId(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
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