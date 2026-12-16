import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../services/auth_flow.dart';
import 'api_config.dart';
import 'api_error.dart';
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

  static const String _demoSellerId = '66666666-6666-6666-6666-666666666666';

  String get _centralBase => '${ApiConfig.apiBaseUrl}/api/v1';

  String get _sellerIdForOrders {
    final uid = AuthFlow.instance.firebaseUid?.trim();
    // In this deployment seller businesses are keyed by seller_business id (UUID).
    // If the logged-in id is not a UUID, fall back to the demo seller business.
    final isUuid = uid != null &&
        RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
            .hasMatch(uid);
    return isUuid ? uid : _demoSellerId;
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
    // Try central backend first (interconnected mode)
    try {
      final sellerId = _sellerIdForOrders;
      final uri = Uri.parse('$_centralBase/seller/orders?sellerId=$sellerId');
      final response = await _client.get(uri, headers: {'Accept': 'application/json'});
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = _decode(response.body);
        if (decoded is List) {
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
          return orders;
        }
      } else {
        debugPrint('Central seller orders fetch failed: ${response.statusCode} ${response.body}');
      }
    } catch (e) {
      debugPrint('Central seller orders fetch failed, falling back: $e');
    }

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
  Future<Order> updateOrderStatus({
    required Object orderId,
    required OrderStatus status,
  }) async {
    // Central backend mode: treat orderId as fulfilment/order id string
    try {
      final id = orderId.toString();
      final uri = Uri.parse('$_centralBase/seller/fulfilments/$id/status');
      final resp = await _client.post(uri, headers: {'Content-Type':'application/json','Accept':'application/json'}, body: jsonEncode({'status': status.value.toUpperCase()}));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        // return a minimal updated order; UI refreshes list anyway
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