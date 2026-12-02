import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum OrderStatus {
  pending('pending', 'Pending'),
  accepted('accepted', 'Accepted'),
  confirmed('confirmed', 'Confirmed'),
  delivered('delivered', 'Delivered'),
  rejected('rejected', 'Rejected'),
  cancelled('cancelled', 'Cancelled');

  const OrderStatus(this.value, this.label);
  final String value;
  final String label;

  static OrderStatus parseStatus(String? value) {
    switch (value) {
      case 'accepted':
        return OrderStatus.accepted;
      case 'confirmed':
        return OrderStatus.confirmed;
      case 'delivered':
        return OrderStatus.delivered;
      case 'rejected':
        return OrderStatus.rejected;
      case 'cancelled':
        return OrderStatus.cancelled;
      case 'pending':
      default:
        return OrderStatus.pending;
    }
  }

  static OrderStatus parseLabel(String? label) {
    switch (label) {
      case 'Accepted':
        return OrderStatus.accepted;
      case 'Confirmed':
        return OrderStatus.confirmed;
      case 'Delivered':
        return OrderStatus.delivered;
      case 'Rejected':
        return OrderStatus.rejected;
      case 'Cancelled':
        return OrderStatus.cancelled;
      case 'Pending':
      default:
        return OrderStatus.pending;
    }
  }
}

/// Dashboard grouping for an order's current status.
///
/// Delivered orders are completed sales. Pending/accepted/confirmed orders are
/// still in progress. Rejected and cancelled orders are kept as a separate
/// "other" bucket so the total is never silently forced to equal
/// `complete + progress`.
enum OrderStatusGroup { complete, progress, other }

extension OrderStatusGrouping on OrderStatus {
  OrderStatusGroup get dashboardGroup => switch (this) {
    OrderStatus.delivered => OrderStatusGroup.complete,
    OrderStatus.pending ||
    OrderStatus.accepted ||
    OrderStatus.confirmed => OrderStatusGroup.progress,
    OrderStatus.rejected || OrderStatus.cancelled => OrderStatusGroup.other,
  };
}

/// One seller's order breakdown, derived from a single deduplicated set of
/// order ids. `total` includes every group, so it intentionally may be larger
/// than `complete + progress` when rejected/cancelled orders exist.
class OrderCounts {
  const OrderCounts({
    this.total = 0,
    this.complete = 0,
    this.progress = 0,
    this.other = 0,
  });

  final int total;
  final int complete;
  final int progress;
  final int other;

  static const OrderCounts empty = OrderCounts();

  int get grouped => complete + progress + other;

  bool get isConsistent => grouped == total;
}

enum PickupType {
  buyerPickup('buyer_pickup', 'Buyer Pickup'),
  delivery('delivery', 'Delivery');

  const PickupType(this.value, this.label);
  final String value;
  final String label;

  static PickupType parsePickupType(String? value) {
    switch (value) {
      case 'delivery':
        return PickupType.delivery;
      case 'buyer_pickup':
      default:
        return PickupType.buyerPickup;
    }
  }
}

enum OrderItemUnit {
  kg('kg'),
  liters('liters'),
  pieces('pieces'),
  bundles('bundles');

  const OrderItemUnit(this.label);
  final String label;
}

class OrderItem {
  const OrderItem({
    required this.id,
    required this.orderId,
    required this.productId,
    required this.quantity,
    required this.unit,
    required this.rate,
    required this.totalPrice,
    required this.productName,
  });

  final int id;
  final int orderId;
  final int productId;
  final int quantity;
  final String unit;
  final double rate;
  final double totalPrice;
  final String productName;

  factory OrderItem.fromJson(Map<String, dynamic> json) => OrderItem(
    id: json['id'] as int? ?? 0,
    orderId: json['order_id'] as int? ?? 0,
    productId: json['product_id'] as int? ?? 0,
    quantity: json['quantity'] as int? ?? 0,
    unit: json['unit'] as String? ?? 'kg',
    rate: (json['rate'] as num?)?.toDouble() ?? 0.0,
    totalPrice: (json['total_price'] as num?)?.toDouble() ?? 0.0,
    productName: json['product_name'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'order_id': orderId,
    'product_id': productId,
    'quantity': quantity,
    'unit': unit,
    'rate': rate,
    'total_price': totalPrice,
    'product_name': productName,
  };
}

class Order {
  const Order({
    required this.id,
    required this.orderId,
    required this.buyerId,
    required this.sellerId,
    required this.totalAmount,
    required this.deliveryCharges,
    required this.status,
    required this.pickupType,
    this.expectedPickupDate,
    this.buyerNote,
    this.sellerNote,
    this.buyerPickupEnabled = true,
    this.deliveryEnabled = false,
    this.items = const <OrderItem>[],
    this.createdAt,
    this.updatedAt,
    this.buyerName,
    this.buyerLocation,
    this.buyerPhone,
  });

  final int id;
  final String orderId;
  final String buyerId;
  final String sellerId;
  final double totalAmount;
  final double deliveryCharges;
  final OrderStatus status;
  final PickupType pickupType;
  final DateTime? expectedPickupDate;
  final String? buyerNote;
  final String? sellerNote;
  final bool buyerPickupEnabled;
  final bool deliveryEnabled;
  final List<OrderItem> items;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? buyerName;
  final String? buyerLocation;
  final String? buyerPhone;

  double get subtotal => items.fold(0.0, (sum, item) => sum + item.totalPrice);
  double get finalTotal => subtotal + deliveryCharges;

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: json['id'] as int? ?? 0,
    orderId: json['order_id'] as String? ?? '',
    buyerId: json['buyer_id'] as String? ?? '',
    sellerId: json['seller_id'] as String? ?? '',
    totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0.0,
    deliveryCharges: (json['delivery_charges'] as num?)?.toDouble() ?? 0.0,
    status: OrderStatus.parseStatus(json['status'] as String?),
    pickupType: PickupType.parsePickupType(json['pickup_type'] as String?),
    expectedPickupDate: json['expected_pickup_date'] != null
        ? DateTime.parse(json['expected_pickup_date'])
        : null,
    buyerNote: json['buyer_note'] as String?,
    sellerNote: json['seller_note'] as String?,
    buyerPickupEnabled: json['buyer_pickup_enabled'] as bool? ?? true,
    deliveryEnabled: json['delivery_enabled'] as bool? ?? false,
    createdAt: json['created_at'] != null
        ? DateTime.parse(json['created_at'])
        : null,
    updatedAt: json['updated_at'] != null
        ? DateTime.parse(json['updated_at'])
        : null,
    buyerName: json['buyer_name'] as String?,
    buyerLocation: json['buyer_location'] as String?,
    buyerPhone: json['buyer_phone'] as String?,
  );

  Order copyWith({
    int? id,
    String? orderId,
    String? buyerId,
    String? sellerId,
    double? totalAmount,
    double? deliveryCharges,
    OrderStatus? status,
    PickupType? pickupType,
    DateTime? expectedPickupDate,
    String? buyerNote,
    String? sellerNote,
    bool? buyerPickupEnabled,
    bool? deliveryEnabled,
    List<OrderItem>? items,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? buyerName,
    String? buyerLocation,
    String? buyerPhone,
  }) => Order(
    id: id ?? this.id,
    orderId: orderId ?? this.orderId,
    buyerId: buyerId ?? this.buyerId,
    sellerId: sellerId ?? this.sellerId,
    totalAmount: totalAmount ?? this.totalAmount,
    deliveryCharges: deliveryCharges ?? this.deliveryCharges,
    status: status ?? this.status,
    pickupType: pickupType ?? this.pickupType,
    expectedPickupDate: expectedPickupDate ?? this.expectedPickupDate,
    buyerNote: buyerNote ?? this.buyerNote,
    sellerNote: sellerNote ?? this.sellerNote,
    buyerPickupEnabled: buyerPickupEnabled ?? this.buyerPickupEnabled,
    deliveryEnabled: deliveryEnabled ?? this.deliveryEnabled,
    items: items ?? this.items,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    buyerName: buyerName ?? this.buyerName,
    buyerLocation: buyerLocation ?? this.buyerLocation,
    buyerPhone: buyerPhone ?? this.buyerPhone,
  );
}

/// The identity and status an order list publishes for the dashboard and
/// notification surfaces. No display text or amount is duplicated here.
class OrderSummary {
  const OrderSummary({required this.orderId, required this.status});

  final String orderId;
  final OrderStatus status;
}

class OrderStore extends ChangeNotifier {
  OrderStore._() {
    _ready = _init();
  }

  Future<void> _init() async {
    await _loadSavedStatuses();
  }

  static final OrderStore instance = OrderStore._();
  static const String _statusStorageKey = 'seller_order_statuses_v1';

  List<Order> _orders = <Order>[];
  bool _isLoading = false;
  String? _loadError;
  Map<String, OrderStatus> _localStatus = <String, OrderStatus>{};
  late final Future<void> _ready;

  /// Order ids and statuses published by the visible order list. Both the
  /// dashboard and the notification list derive their numbers from here (or
  /// from loaded backend orders), so no UI literal can drift out of sync.
  final List<OrderSummary> _feed = <OrderSummary>[];

  List<Order> get orders => List.unmodifiable(_orders);
  List<OrderSummary> get orderSummaries => List.unmodifiable(_feed);
  bool get isLoading => _isLoading;

  /// Last load failure, when the caller reported one. UI surfaces that show
  /// counts use this to render an unavailable placeholder instead of zeros
  /// that could be mistaken for a real empty account.
  String? get loadError => _loadError;

  /// Dashboard numbers from one deduplicated set of order ids. Both the
  /// published My Orders feed and any loaded backend orders are included;
  /// persisted local status moves win, and a loaded [Order] wins over a feed
  /// row for the same id.
  OrderCounts get dashboardCounts {
    final Map<String, OrderStatus> effective = <String, OrderStatus>{};
    for (final OrderSummary entry in _feed) {
      if (entry.orderId.isEmpty) continue;
      effective.putIfAbsent(
        entry.orderId,
        () => _localStatus[entry.orderId] ?? entry.status,
      );
    }
    for (final Order order in _orders) {
      if (order.orderId.isEmpty) continue;
      effective[order.orderId] = _localStatus[order.orderId] ?? order.status;
    }

    int complete = 0;
    int progress = 0;
    int other = 0;
    for (final OrderStatus status in effective.values) {
      switch (status.dashboardGroup) {
        case OrderStatusGroup.complete:
          complete++;
        case OrderStatusGroup.progress:
          progress++;
        case OrderStatusGroup.other:
          other++;
      }
    }
    return OrderCounts(
      total: effective.length,
      complete: complete,
      progress: progress,
      other: other,
    );
  }

  Future<void> get ready => _ready;

  /// Publishes the orders currently shown in My Orders. Unchanged feeds do
  /// not notify, so a list rebuild cannot loop back into itself.
  void setFeed(List<OrderSummary> feed) {
    final bool unchanged =
        _feed.length == feed.length &&
        _feed.asMap().entries.every(
          (MapEntry<int, OrderSummary> entry) =>
              entry.value.orderId == feed[entry.key].orderId &&
              entry.value.status == feed[entry.key].status,
        );
    final bool hadError = _loadError != null;
    if (unchanged) {
      if (hadError) {
        _loadError = null;
        notifyListeners();
      }
      return;
    }
    _loadError = null;
    _feed
      ..clear()
      ..addAll(feed);
    notifyListeners();
  }

  /// Active orders are the ones the seller has accepted, not arbitrary UI
  /// counters. Persisted local status moves win over the seeded status.
  int get activeOrdersCount => _countWithStatus(OrderStatus.accepted);

  /// "New orders" are the pending orders waiting for the seller's decision.
  int get newOrdersCount => _countWithStatus(OrderStatus.pending);

  /// Stable ids of the pending orders, used to open exactly those orders.
  List<String> get newOrderIds => _idsWithStatus(OrderStatus.pending);

  int _countWithStatus(OrderStatus status) => _idsWithStatus(status).length;

  List<String> _idsWithStatus(OrderStatus status) {
    final Set<String> ids = <String>{};
    for (final OrderSummary entry in _feed) {
      if ((_localStatus[entry.orderId] ?? entry.status) == status) {
        ids.add(entry.orderId);
      }
    }
    for (final Order order in _orders) {
      if ((_localStatus[order.orderId] ?? order.status) == status) {
        ids.add(order.orderId);
      }
    }
    return ids.toList(growable: false);
  }

  /// The loaded order with this exact id, used by Order Details for the
  /// buyer's real name, location and phone. Never an index into the list.
  Order? orderForId(String orderId) {
    for (final Order order in _orders) {
      if (order.orderId == orderId) return order;
    }
    return null;
  }

  OrderStatus? statusFor(String orderId) => _localStatus[orderId];
  OrderStatus statusOf(
    String orderId, {
    OrderStatus fallback = OrderStatus.pending,
  }) => _localStatus[orderId] ?? fallback;

  Future<void> _loadSavedStatuses() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_statusStorageKey);
    if (saved == null || saved.isEmpty) return;

    final decoded = Map<String, dynamic>.from(
      // Stored JSON is decoded below using dart:convert.
      jsonDecode(saved) as Map,
    );
    _localStatus = decoded.map(
      (key, value) => MapEntry(key, OrderStatus.parseStatus(value as String?)),
    );
    _applyStatusesToOrders();
    notifyListeners();
  }

  Future<void> _saveStatuses() async {
    final prefs = await SharedPreferences.getInstance();
    final serialized = _localStatus.map(
      (key, status) => MapEntry(key, status.value),
    );
    await prefs.setString(_statusStorageKey, jsonEncode(serialized));
  }

  void _applyStatusesToOrders() {
    if (_orders.isEmpty || _localStatus.isEmpty) return;
    _orders = List<Order>.unmodifiable(
      _orders.map((order) {
        final savedStatus = _localStatus[order.orderId];
        return savedStatus == null
            ? order
            : order.copyWith(status: savedStatus);
      }),
    );
  }

  Future<void> markOrder(String orderId, OrderStatus status) async {
    if (orderId.isEmpty) return;
    await _ready;
    if (_localStatus[orderId] == status) return;

    _localStatus[orderId] = status;
    final index = _orders.indexWhere((order) => order.orderId == orderId);
    if (index != -1) {
      final updated = List<Order>.of(_orders);
      updated[index] = updated[index].copyWith(status: status);
      _orders = List<Order>.unmodifiable(updated);
    }
    await _saveStatuses();
    notifyListeners();
  }

  Future<void> setOrders(List<Order> orders) async {
    await _ready;
    _loadError = null;
    _orders = List<Order>.unmodifiable(
      orders.map((order) {
        final savedStatus = _localStatus[order.orderId];
        return savedStatus == null
            ? order
            : order.copyWith(status: savedStatus);
      }),
    );
    notifyListeners();
  }

  Future<void> addOrder(Order order) async {
    await _ready;
    _loadError = null;
    final savedStatus = _localStatus[order.orderId];
    final orderToAdd = savedStatus == null
        ? order
        : order.copyWith(status: savedStatus);
    _orders = <Order>[orderToAdd, ..._orders];
    notifyListeners();
  }

  Future<void> clear() async {
    await _ready;
    _orders = <Order>[];
    _feed.clear();
    _localStatus.clear();
    _loadError = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_statusStorageKey);
    notifyListeners();
  }

  void setLoading(bool loading) {
    if (_isLoading != loading) {
      _isLoading = loading;
      notifyListeners();
    }
  }

  /// Reports a failed load so count surfaces can show an unavailable state
  /// instead of inventing numbers. A later successful [setOrders] or
  /// [setFeed] clears it.
  void setLoadError(String? message) {
    final String? normalized = message?.trim().isEmpty ?? true
        ? null
        : message!.trim();
    if (_loadError == normalized) return;
    _loadError = normalized;
    notifyListeners();
  }
}
