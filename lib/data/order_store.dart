import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'wallet_store.dart';

/// Backend rows may carry either a legacy integer id or a UUID string. The
/// app only uses [Order.id] for display/keys; `order_id` is the stable identity
/// everywhere else, so an unconvertible id simply becomes 0 instead of
/// throwing while parsing a whole orders response (BUG-002).
int _parseNumericId(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

/// Backend rows may send coordinates as a number or a numeric string. Missing
/// values stay null so the Delivery Partner sync can report an explicit gap
/// instead of inventing a location.
double? _parseOptionalDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value == null) return null;
  return double.tryParse(value.toString().trim());
}


/// First non-empty text value from [keys]. Buyer orders and Seller orders use
/// different column names for the same concept (`name` vs `product_name`,
/// `customer_name` vs `buyer_name`), so every shared field is read through a
/// small fallback list instead of assuming one producer's schema.
String _firstText(Map<String, dynamic> json, List<String> keys) {
  for (final String key in keys) {
    final Object? value = json[key];
    if (value == null) continue;
    final String text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}

String? _optionalText(Map<String, dynamic> json, List<String> keys) {
  final String text = _firstText(json, keys);
  return text.isEmpty ? null : text;
}

double? _firstDouble(Map<String, dynamic> json, List<String> keys) {
  for (final String key in keys) {
    final Object? value = json[key];
    if (value is num) return value.toDouble();
    if (value is String) {
      final double? parsed = double.tryParse(value.trim());
      if (parsed != null) return parsed;
    }
  }
  return null;
}

int? _firstInt(Map<String, dynamic> json, List<String> keys) {
  for (final String key in keys) {
    final Object? value = json[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final int? parsed = int.tryParse(value.trim());
      if (parsed != null) return parsed;
    }
  }
  return null;
}

/// Buyer rows carry `pickup_type = buyer_pickup` from the shared schema's
/// default even when `delivery_enabled` is true. The explicit delivery flag
/// wins so those orders reach the delivery dispatch path.
PickupType _pickupTypeFromJson(Map<String, dynamic> json) {
  if (json['delivery_enabled'] == true) return PickupType.delivery;
  final String raw = (json['pickup_type'] as String? ?? '').trim();
  return raw == 'delivery' ? PickupType.delivery : PickupType.buyerPickup;
}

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

  /// Parses the seller and customer app vocabularies into the six UI states.
  ///
  /// The customer app writes `placed` on creation and can write `preparing`
  /// while the seller works the order, so those aliases must not fall through
  /// to Pending. Case and surrounding whitespace are ignored because older
  /// rows were not normalised. The DB constraint only permits known values;
  /// anything unexpected still degrades to Pending instead of throwing.
  static OrderStatus parseStatus(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'preparing':
      case 'accepted':
        return OrderStatus.accepted;
      case 'confirmed':
        return OrderStatus.confirmed;
      case 'completed':
      case 'delivered':
        return OrderStatus.delivered;
      case 'rejected':
        return OrderStatus.rejected;
      case 'cancelled':
        return OrderStatus.cancelled;
      case 'placed':
      case 'pending':
      default:
        return OrderStatus.pending;
    }
  }

  /// Label shown in the order list and status pills.
  ///
  /// The backend state is `delivered`, but sellers see the completed sale as
  /// "Completed" everywhere so the list, details pill and progress strip agree.
  String get displayLabel =>
      this == OrderStatus.delivered ? 'Completed' : label;

  static OrderStatus parseLabel(String? label) => parseStatus(label);
}

/// The seller-side lifecycle: pending → accepted → confirmed → delivered,
/// with rejection/cancellation ending the order early.
///
/// Production writes go through `SellerOrderRepository`, which checks this
/// before touching the store or the backend. `OrderStore.markOrder` stays a
/// low-level state writer so timestamp/reconciliation code and sample orders
/// can still record arbitrary snapshots.
extension OrderStatusTransitions on OrderStatus {
  bool get isTerminal =>
      this == OrderStatus.delivered ||
      this == OrderStatus.rejected ||
      this == OrderStatus.cancelled;

  /// How far through the happy path a status is; terminal statuses rank 0
  /// because they are handled separately by [isTerminal].
  int get progressRank => switch (this) {
    OrderStatus.pending => 0,
    OrderStatus.accepted => 1,
    OrderStatus.confirmed => 2,
    OrderStatus.delivered => 3,
    OrderStatus.rejected || OrderStatus.cancelled => 0,
  };

  /// Whether the seller flow may move from this status to [next].
  ///
  /// Re-applying the current status is always allowed so callers are
  /// idempotent; everything else must follow the lifecycle.
  bool canTransitionTo(OrderStatus next) {
    if (next == this) return true;
    return switch (this) {
      OrderStatus.pending =>
        next == OrderStatus.accepted ||
            next == OrderStatus.rejected ||
            next == OrderStatus.cancelled,
      OrderStatus.accepted =>
        next == OrderStatus.confirmed ||
            next == OrderStatus.rejected ||
            next == OrderStatus.cancelled,
      OrderStatus.confirmed => next == OrderStatus.delivered,
      OrderStatus.delivered ||
      OrderStatus.rejected ||
      OrderStatus.cancelled => false,
    };
  }

  /// Which status wins when a locally recorded status meets a freshly fetched
  /// backend status.
  ///
  /// A terminal backend status always wins (another device finished the
  /// order). A terminal local status survives a lagging backend row until the
  /// write syncs. For two in-flight statuses the further one wins, so a
  /// refresh can never move Confirmed back to Accepted.
  OrderStatus preferRemote(OrderStatus remote) {
    if (remote.isTerminal) return remote;
    if (isTerminal) return this;
    return remote.progressRank >= progressRank ? remote : this;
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
    this.active = 0,
    this.other = 0,
  });

  final int total;
  final int complete;
  final int progress;

  /// Accepted + Confirmed — the same grouping as the My Orders Active tab.
  final int active;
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
    this.imageUrl,
  });

  final int id;
  final int orderId;
  final int productId;
  final int quantity;
  final String unit;
  final double rate;
  final double totalPrice;
  final String productName;

  /// Product photo for this line, stored next to [productName] on
  /// `order_items.product_image` or `order_items.image_url` (same
  /// denormalisation, so one round trip renders the whole card).
  final String? imageUrl;

  /// Stored product photo, or a matching bundled produce photo for older
  /// sample rows that have no image saved in the order item.
  String? get displayImageUrl {
    final String? stored = imageUrl?.trim();
    if (stored != null && stored.isNotEmpty) return stored;

    final String name = productName.toLowerCase();
    if (name.contains('tomato')) return 'assets/order/tomatoes.png';
    if (name.contains('chilli') || name.contains('chili')) {
      return 'assets/order/chillies.png';
    }
    if (name.contains('carrot')) return 'assets/products/carrots.jpg';
    if (name.contains('spinach')) return 'assets/products/spinach.jpg';
    return null;
  }

  /// What this line costs. `total_price` wins when the row carries one;
  /// quantity x rate is computed instead so a row whose total was never
  /// written still renders a correct price instead of `₹0`.
  double get lineTotal =>
      totalPrice != 0 ? totalPrice : quantity.toDouble() * rate;

  /// `"20 kg"` style quantity label used by the Order Items card.
  String get quantityLabel => unit.isEmpty ? '$quantity' : '$quantity $unit';

  factory OrderItem.fromJson(Map<String, dynamic> json) {
    // The customer app writes `name`/`current_price`; earlier seller rows
    // wrote `product_name`/`rate`. Read whichever pair is populated so Order
    // Details always matches the database row instead of rendering "Item"
    // at ₹0.
    final int quantity = _firstInt(json, const <String>['quantity', 'qty']) ?? 0;
    final double storedRate =
        _firstDouble(json, const <String>['rate']) ?? 0.0;
    // The live customer columns leave `rate` at 0 and carry the price in
    // `current_price`, so a zero stored rate must fall through.
    final double rate = storedRate > 0
        ? storedRate
        : _firstDouble(json, const <String>[
                'current_price',
                'price',
              ]) ??
              0.0;
    double totalPrice =
        _firstDouble(json, const <String>['total_price', 'line_total']) ?? 0.0;
    // Buyer rows store only `current_price`; the seller UI (and the dispatch
    // payload) needs a line total, so derive it when the producer left the
    // seller-side column at its default 0.
    if (totalPrice == 0 && rate != 0 && quantity != 0) {
      totalPrice = rate * quantity;
    }
    final String unit = _firstText(json, const <String>['unit']);
    return OrderItem(
      id: _parseNumericId(json['id']),
      orderId: _parseNumericId(json['order_id']),
      productId: _parseNumericId(json['product_id']),
      quantity: quantity,
      unit: unit.isEmpty ? 'kg' : unit,
      rate: rate,
      totalPrice: totalPrice,
      productName: _firstText(json, const <String>[
        'product_name',
        'name',
        'title',
      ]),
      imageUrl: _optionalText(json, const <String>[
        'product_image',
        'image_url',
        'imageUrl',
      ]),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'order_id': orderId,
    'product_id': productId,
    'quantity': quantity,
    'unit': unit,
    'rate': rate,
    'total_price': totalPrice,
    'product_name': productName,
    if (imageUrl != null) 'product_image': imageUrl,
  };
}

/// Whether [orderId] belongs to the demo/test catalog that the debug pickup
/// RPC understands. Real buyer orders (`#ON…`) never match.
bool isTestOrderId(String orderId) {
  final String id = orderId.trim().toUpperCase();
  return id.startsWith('#AN-TEST-') ||
      id.startsWith('#DEMO-') ||
      id.startsWith('#NX') ||
      id.startsWith('VPX-') ||
      id.startsWith('#VPX-');
}

/// Whether [orderId] is an app-created local test order (`#NXT…`, the My
/// Orders "Test order" shortcut). These orders live only in the in-memory
/// [OrderStore] and are never inserted into Supabase, so every lifecycle
/// step for them (accept → pickup code → delivered) must stay local; sending
/// them to a backend RPC/PATCH can only fail with "not found" (surfaced as
/// "Order already completed." by the debug-pickup fallback).
bool isLocalTestOrderId(String orderId) {
  final String id = orderId.trim().toUpperCase();
  return id.startsWith('#NXT') || id.startsWith('VPX-') || id.startsWith('#VPX-');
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
    this.statusChangedAt,
    this.deliveredAt,
    this.pickupCode,
    this.buyerName,
    this.buyerLocation,
    this.buyerPhone,
    this.buyerType,
    this.buyerLatitude,
    this.buyerLongitude,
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

  /// When the order entered its *current* status. Written by the backend
  /// trigger on a real status change; the app records a local fallback while
  /// offline. Pending orders keep displaying [createdAt] instead.
  final DateTime? statusChangedAt;

  /// When the order actually moved to Delivered. Written by the backend
  /// trigger on the status transition; the app only falls back to a local
  /// timestamp while offline (BUG-002).
  final DateTime? deliveredAt;

  /// 4-digit pickup/completion code for demo/test orders (stored on record).
  final String? pickupCode;
  final String? buyerName;
  final String? buyerLocation;
  final String? buyerPhone;

  /// Buyer category badge ("Retailer", "Mess", …). Optional: the `orders`
  /// table does not carry it, so screens fall back to a neutral default.
  final String? buyerType;

  /// Delivery coordinates for the buyer, when the order row carries them.
  ///
  /// The current Seller `orders` schema does not store these columns, so they
  /// stay null for every live row until the agreed backend exposes them. They
  /// are parsed here so the dispatch payload can send real coordinates the
  /// moment they become available, without another model change.
  final double? buyerLatitude;
  final double? buyerLongitude;

  bool get hasDeliveryCoordinates =>
      buyerLatitude != null && buyerLongitude != null;

  double get subtotal => items.fold(0.0, (sum, item) => sum + item.lineTotal);
  double get finalTotal => subtotal + deliveryCharges;

  /// Number of product lines on this order — the single value both the
  /// My Orders list ("5 items") and the Order Details card count from, so
  /// the two can never disagree (BUG-015).
  int get itemCount => items.length;

  /// True when [items] carries at least one line.
  bool get hasItems => items.isNotEmpty;

  factory Order.fromJson(Map<String, dynamic> json) {
    final List<dynamic> rawItems = (json['order_items'] as List<dynamic>?) ??
        (json['items'] as List<dynamic>?) ??
        (json['orderItems'] as List<dynamic>?) ??
        const <dynamic>[];
    final List<OrderItem> items = <OrderItem>[
      for (final Object? raw in rawItems)
        if (raw is Map<String, dynamic>) OrderItem.fromJson(raw),
    ];
    final double parsedTotal =
        _firstDouble(json, const <String>['total_amount', 'totalAmount']) ?? 0.0;
    final double parsedDelivery =
        _firstDouble(json, const <String>['delivery_charges', 'delivery_fee', 'deliveryCharges']) ??
            0.0;
    final double itemsSubtotal =
        items.fold<double>(0.0, (double sum, OrderItem item) => sum + item.lineTotal);
    final double resolvedTotal = parsedTotal > 0
        ? parsedTotal
        : (itemsSubtotal > 0 ? itemsSubtotal + parsedDelivery : 0.0);

    return Order(
    id: _parseNumericId(json['id']),
    orderId: (json['order_id'] ?? json['orderId'] ?? '').toString(),
    buyerId: (json['buyer_id'] ?? json['buyerId'] ?? '').toString(),
    sellerId: (json['seller_id'] ?? json['sellerId'] ?? '').toString(),
    totalAmount: resolvedTotal,
    // Buyer rows keep the customer app's `delivery_fee`; Seller rows use
    // `delivery_charges`. Read both so the same order totals render the same
    // in either app.
    deliveryCharges: parsedDelivery,
    status: OrderStatus.parseStatus((json['status'] ?? '').toString()),
    pickupType: _pickupTypeFromJson(json),
    expectedPickupDate: json['expected_pickup_date'] != null
        ? DateTime.tryParse(json['expected_pickup_date'].toString())
        : (json['expectedPickupDate'] != null
            ? DateTime.tryParse(json['expectedPickupDate'].toString())
            : null),
    buyerNote: (json['buyer_note'] ?? json['buyerNote']) as String?,
    sellerNote: (json['seller_note'] ?? json['sellerNote']) as String?,
    buyerPickupEnabled: json['buyer_pickup_enabled'] as bool? ?? json['buyerPickupEnabled'] as bool? ?? true,
    deliveryEnabled:
        json['delivery_enabled'] as bool? ??
        json['deliveryEnabled'] as bool? ??
        (_pickupTypeFromJson(json) == PickupType.delivery),
    // Embedded order_items rows (also accept `items` aliases).
    items: items,
    createdAt: json['created_at'] != null
        ? DateTime.tryParse(json['created_at'].toString())
        : (json['createdAt'] != null ? DateTime.tryParse(json['createdAt'].toString()) : null),
    updatedAt: json['updated_at'] != null
        ? DateTime.tryParse(json['updated_at'].toString())
        : (json['updatedAt'] != null ? DateTime.tryParse(json['updatedAt'].toString()) : null),
    statusChangedAt: json['status_changed_at'] != null
        ? DateTime.tryParse(json['status_changed_at'].toString())
        : (json['statusChangedAt'] != null ? DateTime.tryParse(json['statusChangedAt'].toString()) : null),
    deliveredAt: json['delivered_at'] != null
        ? DateTime.tryParse(json['delivered_at'].toString())
        : (json['deliveredAt'] != null ? DateTime.tryParse(json['deliveredAt'].toString()) : null),
    pickupCode: _optionalText(json, const <String>[
      'pickup_code',
      'completion_code',
    ]),
    // The buyer app writes `customer_name` / `customer_phone` /
    // `delivery_address`; the Seller app reads the denormalised `buyer_*`
    // copies. Fall back so a buyer-created order is never blank in the
    // Seller UI.
    buyerName: _optionalText(json, const <String>[
      'buyer_name',
      'customer_name',
    ]),
    buyerLocation: _optionalText(json, const <String>[
      'buyer_location',
      'delivery_address',
      'city',
    ]),
    buyerPhone: _optionalText(json, const <String>[
      'buyer_phone',
      'customer_phone',
    ]),
    buyerType: _optionalText(json, const <String>['buyer_type']),
    buyerLatitude: _parseOptionalDouble(
      json['buyer_latitude'] ?? json['delivery_latitude'],
    ),
    buyerLongitude: _parseOptionalDouble(
      json['buyer_longitude'] ?? json['delivery_longitude'],
    ),
  );
  }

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
    DateTime? statusChangedAt,
    DateTime? deliveredAt,
    String? pickupCode,
    String? buyerName,
    String? buyerLocation,
    String? buyerPhone,
    String? buyerType,
    double? buyerLatitude,
    double? buyerLongitude,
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
    statusChangedAt: statusChangedAt ?? this.statusChangedAt,
    deliveredAt: deliveredAt ?? this.deliveredAt,
    pickupCode: pickupCode ?? this.pickupCode,
    buyerName: buyerName ?? this.buyerName,
    buyerLocation: buyerLocation ?? this.buyerLocation,
    buyerPhone: buyerPhone ?? this.buyerPhone,
    buyerType: buyerType ?? this.buyerType,
    buyerLatitude: buyerLatitude ?? this.buyerLatitude,
    buyerLongitude: buyerLongitude ?? this.buyerLongitude,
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
    _ready = _loadSavedOverrides();
  }

  static final OrderStore instance = OrderStore._();
  static const String _statusStorageKey = 'seller_order_statuses_v1';

  /// Delivery completion instants, kept apart from statuses so a status-only
  /// write can never erase the time an order was marked Delivered (BUG-002).
  static const String _deliveryTimeStorageKey =
      'seller_order_delivery_times_v1';

  /// Per-order instants of the last real status move. Kept apart from
  /// statuses so a status-only write can never erase the time it happened.
  static const String _statusTimeStorageKey = 'seller_order_status_times_v1';

  List<Order> _orders = <Order>[];
  bool _isLoading = false;
  String? _loadError;
  Map<String, OrderStatus> _localStatus = <String, OrderStatus>{};
  Map<String, DateTime> _deliveryTimes = <String, DateTime>{};
  Map<String, DateTime> _statusTimes = <String, DateTime>{};
  late final Future<void> _ready;

  /// Isolated sample-order mode for tests. Sample rows never touch the real
  /// status maps or SharedPreferences.
  bool _sampleMode = false;
  List<Order> _sampleOrders = <Order>[];
  final Map<String, OrderStatus> _sampleStatus = <String, OrderStatus>{};
  final Map<String, DateTime> _sampleDeliveryTimes = <String, DateTime>{};
  final Map<String, DateTime> _sampleStatusTimes = <String, DateTime>{};

  bool get sampleMode => _sampleMode;

  /// Returns the test pickup code for an order in the isolated local sample
  /// catalog (stored on the order when available).
  String? samplePickupCodeFor(String orderId) {
    if (!_sampleMode) return null;
    final Order? order = orderById(orderId);
    if (order == null) return null;
    final String? stored = order.pickupCode?.trim();
    if (stored != null && RegExp(r'^[0-9]{4}$').hasMatch(stored)) {
      return stored;
    }
    final String digits = orderId.replaceAll(RegExp(r'\D'), '');
    final int seed = int.tryParse(digits.isEmpty ? '0' : digits) ?? 0;
    final int code = 1000 + (seed % 9000);
    return code.toString().padLeft(4, '0');
  }

  List<Order> get orders =>
      List.unmodifiable(_sampleMode ? _sampleOrders : _orders);

  List<Order> get _activeOrders => _sampleMode ? _sampleOrders : _orders;
  Map<String, OrderStatus> get _activeStatus =>
      _sampleMode ? _sampleStatus : _localStatus;
  Map<String, DateTime> get _activeDeliveryTimes =>
      _sampleMode ? _sampleDeliveryTimes : _deliveryTimes;
  Map<String, DateTime> get _activeStatusTimes =>
      _sampleMode ? _sampleStatusTimes : _statusTimes;

  /// Set once an authoritative fetch (or a logout clear) has replaced local
  /// state. The saved-override load may still be in flight; this flag makes
  /// its continuation a no-op so old SharedPreferences values cannot reappear
  /// after the server has already answered.
  bool _discardSavedOverrides = false;

  /// Order ids and statuses published by the visible order list. Both the
  /// dashboard and the notification list derive their numbers from here (or
  /// from loaded backend orders), so no UI literal can drift out of sync.
  final List<OrderSummary> _feed = <OrderSummary>[];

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
  ///
  /// Sales from delivered orders, optionally limited to [period]. Same
  /// deduplication as [dashboardCountsForPeriod]: one order id counts once.
  double deliveredSalesForPeriod(WalletPeriod? period) {
    final Map<String, Order> byId = <String, Order>{};
    for (final Order order in orders) {
      if (order.orderId.isEmpty || !isCountableOrder(order)) continue;
      byId[order.orderId] = order;
    }
    final DateTime now = DateTime.now();
    double total = 0;
    for (final Order order in byId.values) {
      final OrderStatus status = _activeStatus[order.orderId] ?? order.status;
      if (status != OrderStatus.delivered) continue;
      final DateTime? when =
          order.deliveredAt ?? order.updatedAt ?? order.createdAt;
      if (period != null && when != null && !_inPeriod(when, period, now)) {
        continue;
      }
      total += order.finalTotal;
    }
    return total;
  }

  /// Delivered-order sales inside an exact local-time window.
  ///
  /// The Sales Overview uses this for a previous-period comparison when a
  /// wallet ledger is unavailable. Orders without any usable timestamp are
  /// intentionally excluded: assigning them to a previous period would make
  /// a growth value look authoritative when it is not.
  double deliveredSalesBetween(
    DateTime startInclusive,
    DateTime endExclusive,
  ) {
    final Map<String, Order> byId = <String, Order>{};
    for (final Order order in orders) {
      if (order.orderId.isEmpty || !isCountableOrder(order)) continue;
      byId[order.orderId] = order;
    }

    double total = 0;
    for (final Order order in byId.values) {
      final OrderStatus status = _activeStatus[order.orderId] ?? order.status;
      if (status != OrderStatus.delivered) continue;

      final DateTime? when =
          order.deliveredAt ?? order.updatedAt ?? order.createdAt;
      if (when == null) continue;
      final DateTime local = when.toLocal();
      if (local.isBefore(startInclusive) || !local.isBefore(endExclusive)) {
        continue;
      }
      total += order.finalTotal;
    }
    return total;
  }

  /// Whether [when] falls inside [period]. Missing timestamps are treated as
  /// "in period" so real orders are never dropped from a count.
  bool _inPeriod(DateTime when, WalletPeriod period, DateTime now) {
    final DateTime local = when.toLocal();
    switch (period) {
      case WalletPeriod.today:
        return local.year == now.year &&
            local.month == now.month &&
            local.day == now.day;
      case WalletPeriod.week:
        final DateTime weekStart =
            DateTime(now.year, now.month, now.day - (now.weekday - 1));
        return !local.isBefore(weekStart);
      case WalletPeriod.month:
        return local.year == now.year && local.month == now.month;
      case WalletPeriod.year:
        return local.year == now.year;
    }
  }

  OrderCounts get dashboardCounts => dashboardCountsForPeriod(null);

  /// Same as [dashboardCounts], but limited to orders created in [period].
  /// When [period] is null, all orders are included.
  OrderCounts dashboardCountsForPeriod(WalletPeriod? period) {
    final Map<String, OrderStatus> effective = <String, OrderStatus>{};
    final Map<String, DateTime?> createdAtById = <String, DateTime?>{};
    final Set<String> hiddenIds = _emptyOrderIds();
    for (final OrderSummary entry in _feed) {
      if (entry.orderId.isEmpty || hiddenIds.contains(entry.orderId)) continue;
      effective.putIfAbsent(
        entry.orderId,
        () => _activeStatus[entry.orderId] ?? entry.status,
      );
      createdAtById.putIfAbsent(entry.orderId, () => null);
    }
    for (final Order order in orders) {
      if (order.orderId.isEmpty || !isCountableOrder(order)) continue;
      effective[order.orderId] = _activeStatus[order.orderId] ?? order.status;
      createdAtById[order.orderId] =
          displayTimestampFor(order) ?? order.createdAt ?? createdAtById[order.orderId];
    }

    final DateTime now = DateTime.now();
    bool inPeriod(DateTime? createdAt) {
      if (period == null) return true;
      // If timestamp is missing, keep the order visible rather than dropping
      // real orders from counts.
      if (createdAt == null) return true;
      return _inPeriod(createdAt, period, now);
    }

    int complete = 0;
    int progress = 0;
    int active = 0;
    int other = 0;
    int total = 0;
    for (final MapEntry<String, OrderStatus> entry in effective.entries) {
      if (!inPeriod(createdAtById[entry.key])) continue;
      total++;
      switch (entry.value.dashboardGroup) {
        case OrderStatusGroup.complete:
          complete++;
        case OrderStatusGroup.progress:
          progress++;
          if (entry.value == OrderStatus.accepted ||
              entry.value == OrderStatus.confirmed) {
            active++;
          }
        case OrderStatusGroup.other:
          other++;
      }
    }
    return OrderCounts(
      total: total,
      complete: complete,
      progress: progress,
      active: active,
      other: other,
    );
  }

  Future<void> get ready => _ready;

  /// Publishes the orders currently shown in My Orders. Unchanged feeds do
  /// not notify, so a list rebuild cannot loop back into itself.
  /// Upserts a full order (details) into the loaded orders list.
  void upsertOrderDetails(Order order) {
    if (order.orderId.isEmpty) return;
    final List<Order> next = List<Order>.from(_orders);
    final int index = next.indexWhere((Order o) => o.orderId == order.orderId);
    if (index == -1) {
      next.insert(0, order);
    } else {
      final Order existing = next[index];
      next[index] = order.copyWith(
        items: order.hasItems ? order.items : existing.items,
        totalAmount: order.totalAmount > 0 ? order.totalAmount : existing.totalAmount,
        deliveryCharges: order.deliveryCharges > 0 ? order.deliveryCharges : existing.deliveryCharges,
      );
    }
    _orders = List<Order>.unmodifiable(next);
    _applyStatusesToOrders();
    notifyListeners();
  }

  void setFeed(List<OrderSummary> feed) {
    final bool unchanged =
        _feed.length == feed.length &&
        _feed.asMap().entries.every(
          (MapEntry<int, OrderSummary> entry) =>
              entry.value.orderId == feed[entry.key].orderId &&
              entry.value.status == feed[entry.key].status,
        );
    if (unchanged) return;
    _feed
      ..clear()
      ..addAll(feed);
    notifyListeners();
  }

  /// Orders the seller has accepted but not yet confirmed/completed.
  ///
  /// This is deliberately accepted-only. The My Orders "Active" tab also
  /// groups Confirmed orders, but dashboard counters and notifications must
  /// keep treating the two states separately.
  int get acceptedOrdersCount => _countWithStatus(OrderStatus.accepted);

  /// Accepted orders only — the dashboard's Active shortcut and the
  /// notification summary use this narrower definition. My Orders' "Active"
  /// tab additionally groups Confirmed orders.
  int get activeOrdersCount => _countWithStatus(OrderStatus.accepted);

  /// My Orders hides orders that carry no item lines. Every count, sales total
  /// and notification derived from this store follows the same visibility
  /// rule, so Home can never announce more "new orders" than the Pending tab
  /// actually shows.
  bool isCountableOrder(Order order) => order.hasItems;

  /// Ids of loaded orders that My Orders hides because they have no items.
  /// Feed-only entries for those ids are suppressed too.
  Set<String> _emptyOrderIds() => <String>{
    for (final Order order in _activeOrders)
      if (order.orderId.isNotEmpty && !isCountableOrder(order)) order.orderId,
  };

  /// "New orders" are the pending orders waiting for the seller's decision.
  int get newOrdersCount => _countWithStatus(OrderStatus.pending);

  /// Stable ids of the pending orders, used to open exactly those orders.
  List<String> get newOrderIds => _idsWithStatus(OrderStatus.pending);

  int _countWithStatus(OrderStatus status) => _idsWithStatus(status).length;

  List<String> _idsWithStatus(OrderStatus status) {
    final Set<String> ids = <String>{};
    final Set<String> hiddenIds = _emptyOrderIds();
    for (final OrderSummary entry in _feed) {
      if (hiddenIds.contains(entry.orderId)) continue;
      if ((_activeStatus[entry.orderId] ?? entry.status) == status) {
        ids.add(entry.orderId);
      }
    }
    for (final Order order in orders) {
      if (!isCountableOrder(order)) continue;
      if ((_activeStatus[order.orderId] ?? order.status) == status) {
        ids.add(order.orderId);
      }
    }
    return ids.toList(growable: false);
  }

  /// The loaded order with this exact id, used by Order Details for the
  /// buyer's real name, location and phone. Never an index into the list.
  Order? orderForId(String orderId) {
    for (final Order order in orders) {
      if (order.orderId == orderId) return order;
    }
    return null;
  }

  /// Alias kept for the screens that already resolve orders by id.
  Order? orderById(String orderId) => orderForId(orderId);

  /// Whether anything has been loaded yet.
  bool get hasOrders => orders.isNotEmpty;

  OrderStatus? statusFor(String orderId) => _activeStatus[orderId];
  OrderStatus statusOf(
    String orderId, {
    OrderStatus fallback = OrderStatus.pending,
  }) => _activeStatus[orderId] ?? fallback;

  /// Completion time captured for [orderId], when one has been recorded.
  DateTime? deliveredAtOf(String orderId) => _activeDeliveryTimes[orderId];

  /// Local instant captured for the current status of [orderId], when known.
  DateTime? statusChangedAtOf(String orderId) => _activeStatusTimes[orderId];

  /// The single timestamp every order screen renders for [order], so My
  /// Orders and Order Details can never disagree (BUG-019, extending BUG-002).
  ///
  /// - Pending keeps the original `createdAt` — the order has not moved yet.
  /// - Delivered shows *when the order was completed*: authoritative backend
  ///   `delivered_at`, then the locally captured completion time, then the
  ///   status instant, last update, creation.
  /// - Every other status shows when it was entered: backend
  ///   `status_changed_at`, then the local status instant, then creation.
  ///
  /// [status] lets callers pass the effective status they already resolved;
  /// otherwise the local override, then [Order.status], is used.
  ///
  /// The returned [DateTime] is handed back untouched — no UTC/local
  /// conversion happens here. Rendering converts exactly once with
  /// `OrderDateFormat.formatDateTime`, which uses the device's local timezone.
  DateTime? displayTimestampFor(Order order, {OrderStatus? status}) {
    final OrderStatus effective =
        status ?? _activeStatus[order.orderId] ?? order.status;
    final DateTime? statusTime =
        order.statusChangedAt ?? _activeStatusTimes[order.orderId];
    final DateTime? deliveredAt =
        order.deliveredAt ?? _activeDeliveryTimes[order.orderId];

    // Completed/delivered orders must always show the actual completion time.
    if (effective == OrderStatus.delivered) {
      return deliveredAt ?? statusTime ?? order.updatedAt ?? order.createdAt;
    }
    if (effective == OrderStatus.pending) {
      return order.createdAt ?? statusTime;
    }
    return statusTime ?? order.createdAt;
  }

  Future<void> _loadSavedOverrides() async {
    await _loadSavedStatuses();
    await _loadSavedDeliveryTimes();
    await _loadSavedStatusTimes();
  }

  Future<void> _loadSavedStatuses() async {
    if (_discardSavedOverrides) return;
    // Never let a missing/broken prefs store poison `_ready`: every writer
    // awaits it, and a rejected future here would surface as an unhandled
    // async error (notably under `flutter test`, where no plugin exists).
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_discardSavedOverrides) return;
      final saved = prefs.getString(_statusStorageKey);
      if (saved == null || saved.isEmpty) return;

      final decoded = Map<String, dynamic>.from(
        // Stored JSON is decoded below using dart:convert.
        jsonDecode(saved) as Map,
      );
      final Map<String, OrderStatus> loaded = decoded.map(
        (key, value) =>
            MapEntry(key, OrderStatus.parseStatus(value as String?)),
      );
      // Statuses marked in this session — possibly before storage became
      // readable — are newer than the snapshot on disk, so they win.
      loaded.addAll(_localStatus);
      _localStatus = loaded;
      _applyStatusesToOrders();
      notifyListeners();
    } catch (_) {
      // Unreadable storage — start with no saved overrides.
    }
  }

  Future<void> _loadSavedDeliveryTimes() async {
    if (_discardSavedOverrides) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_discardSavedOverrides) return;
      final saved = prefs.getString(_deliveryTimeStorageKey);
      if (saved == null || saved.isEmpty) return;

      final decoded = Map<String, dynamic>.from(jsonDecode(saved) as Map);
      final Map<String, DateTime> loaded = <String, DateTime>{};
      decoded.forEach((String key, dynamic value) {
        final DateTime? parsed = DateTime.tryParse(value as String? ?? '');
        if (parsed != null) loaded[key] = parsed.toUtc();
      });
      // Times stamped in this session are newer than the disk snapshot.
      loaded.addAll(_deliveryTimes);
      _deliveryTimes = loaded;
      _applyStatusesToOrders();
      notifyListeners();
    } catch (_) {
      // Unreadable storage — keep the in-memory timestamps.
    }
  }

  Future<void> _loadSavedStatusTimes() async {
    if (_discardSavedOverrides) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_discardSavedOverrides) return;
      final saved = prefs.getString(_statusTimeStorageKey);
      if (saved == null || saved.isEmpty) return;

      final decoded = Map<String, dynamic>.from(jsonDecode(saved) as Map);
      final Map<String, DateTime> loaded = <String, DateTime>{};
      decoded.forEach((String key, dynamic value) {
        final DateTime? parsed = DateTime.tryParse(value as String? ?? '');
        if (parsed != null) loaded[key] = parsed.toUtc();
      });
      // Times stamped in this session are newer than the disk snapshot.
      loaded.addAll(_statusTimes);
      _statusTimes = loaded;
      _applyStatusesToOrders();
      notifyListeners();
    } catch (_) {
      // Unreadable storage — keep the in-memory timestamps.
    }
  }

  Future<void> _saveStatuses() async {
    // Fire-and-forget from the callers' perspective: an unreachable prefs
    // plugin (widget tests, a wedged store) must never block the in-memory
    // status move the caller is waiting on.
    try {
      // Let the disk snapshot load first so this write merges with it
      // instead of replacing saved values with a partial map.
      await _ready;
      final prefs = await SharedPreferences.getInstance();
      final serialized = _localStatus.map(
        (key, status) => MapEntry(key, status.value),
      );
      await prefs.setString(_statusStorageKey, jsonEncode(serialized));
      final serializedTimes = _deliveryTimes.map(
        (key, value) => MapEntry(key, value.toIso8601String()),
      );
      await prefs.setString(
        _deliveryTimeStorageKey,
        jsonEncode(serializedTimes),
      );
      final serializedStatusTimes = _statusTimes.map(
        (key, value) => MapEntry(key, value.toIso8601String()),
      );
      await prefs.setString(
        _statusTimeStorageKey,
        jsonEncode(serializedStatusTimes),
      );
    } catch (_) {
      // Nothing to persist to — the in-memory override still applies.
    }
  }

  /// Picks the status instant when a local move and a server row disagree.
  ///
  /// A saved status that differs from the incoming row means the local move
  /// has not reached Supabase yet, so its newer stamp must survive the
  /// refresh. Otherwise the backend value is authoritative.
  DateTime? _mergedStatusTime(
    Order order,
    OrderStatus? savedStatus,
    DateTime? savedStatusTime,
  ) {
    final bool localMovePending =
        savedStatus != null && savedStatus != order.status;
    if (localMovePending) {
      return savedStatusTime ?? order.statusChangedAt;
    }
    return order.statusChangedAt ?? savedStatusTime;
  }

  void _applyStatusesToOrders() {
    if (_orders.isEmpty ||
        (_localStatus.isEmpty &&
            _deliveryTimes.isEmpty &&
            _statusTimes.isEmpty)) {
      return;
    }
    _orders = List<Order>.unmodifiable(
      _orders.map((order) {
        final savedStatus = _localStatus[order.orderId];
        final savedTime = _deliveryTimes[order.orderId];
        final savedStatusTime = _statusTimes[order.orderId];
        if (savedStatus == null &&
            savedTime == null &&
            savedStatusTime == null) {
          return order;
        }
        final OrderStatus effective = savedStatus == null
            ? order.status
            : savedStatus.preferRemote(order.status);
        // Keep the override map in step with what the row actually shows, so
        // statusOf() and the rendered card cannot disagree after a refresh.
        if (savedStatus != null) _localStatus[order.orderId] = effective;
        return order.copyWith(
          status: effective,
          // Backend timestamps win; the local ones are offline fallbacks.
          statusChangedAt: _mergedStatusTime(
            order,
            savedStatus,
            savedStatusTime,
          ),
          deliveredAt: order.deliveredAt ?? savedTime,
        );
      }),
    );
  }

  /// Moves [orderId] to [status] and records when the move happened.
  ///
  /// The instant is stored in UTC and persisted alongside the status. A call
  /// that would not change the effective status is ignored, so the original
  /// timestamp of a status is never overwritten. [at] exists for tests.
  Future<void> markOrder(
    String orderId,
    OrderStatus status, {
    DateTime? at,
  }) async {
    if (orderId.isEmpty) return;

    final int index = _activeOrders.indexWhere(
      (order) => order.orderId == orderId,
    );
    final OrderStatus? current =
        _activeStatus[orderId] ??
        (index != -1 ? _activeOrders[index].status : null);
    if (current == status) return;

    final DateTime utc = (at ?? DateTime.now()).toUtc();

    // In-memory move first: the UI listens for this, and it must never wait
    // on a prefs store that may be slow or unavailable (BUG-015 fix — the
    // order screens drive their status straight off this store).
    _activeStatus[orderId] = status;
    _activeStatusTimes[orderId] = utc;
    if (index != -1) {
      final updated = List<Order>.of(_activeOrders);
      updated[index] = updated[index].copyWith(
        status: status,
        statusChangedAt: utc,
      );
      if (_sampleMode) {
        _sampleOrders = List<Order>.unmodifiable(updated);
      } else {
        _orders = List<Order>.unmodifiable(updated);
      }
    }
    notifyListeners();

    // Sample moves are intentionally ephemeral: they must never leak into the
    // real seller's saved statuses.
    if (_sampleMode) return;

    // Persistence is best-effort; `_saveStatuses` waits for the disk
    // snapshot to load first so this write cannot drop saved values.
    await _saveStatuses();
  }

  /// Marks [orderId] Delivered and captures the exact moment it happened.
  ///
  /// The timestamp is stored in UTC and used as the local fallback until the
  /// backend's own `delivered_at` arrives (BUG-002). A second call never
  /// overwrites the first completion time.
  Future<void> markDelivered(String orderId, DateTime timestamp) async {
    if (orderId.isEmpty) return;
    if (_activeStatus[orderId] == OrderStatus.delivered &&
        _activeDeliveryTimes[orderId] != null) {
      return;
    }

    final DateTime utc = timestamp.toUtc();
    _activeStatus[orderId] = OrderStatus.delivered;
    _activeDeliveryTimes.putIfAbsent(orderId, () => utc);
    _activeStatusTimes[orderId] = utc;
    final DateTime completion = _activeDeliveryTimes[orderId]!;

    final index = _activeOrders.indexWhere((order) => order.orderId == orderId);
    if (index != -1) {
      final updated = List<Order>.of(_activeOrders);
      updated[index] = updated[index].copyWith(
        status: OrderStatus.delivered,
        statusChangedAt: utc,
        deliveredAt: completion,
        updatedAt: completion,
      );
      if (_sampleMode) {
        _sampleOrders = List<Order>.unmodifiable(updated);
      } else {
        _orders = List<Order>.unmodifiable(updated);
      }
    }
    notifyListeners();
    if (_sampleMode) return;
    await _saveStatuses();
  }

  /// Replaces a loaded order with the row returned by the backend, keeping
  /// the server-generated delivery time as the display source of truth.
  Future<void> applyRemoteOrder(Order remote) async {
    if (_sampleMode) return;
    final String id = remote.orderId;
    final int index = _orders.indexWhere(
      (Order order) => id.isNotEmpty
          ? order.orderId == id
          : remote.id != 0 && order.id == remote.id,
    );
    if (index == -1) return;

    DateTime? completion = remote.deliveredAt?.toUtc();
    if (completion != null) {
      _deliveryTimes[id] = completion;
    } else {
      completion = _deliveryTimes[id];
    }

    // The backend's own status instant wins; the local stamp is the offline
    // fallback when the response predates migration 029.
    DateTime? statusTime = remote.statusChangedAt?.toUtc();
    if (statusTime != null) {
      _statusTimes[id] = statusTime;
    } else {
      statusTime = _statusTimes[id];
    }
    final List<Order> updated = List<Order>.of(_orders);
    final Order local = _orders[index];
    final OrderStatus localStatus = _localStatus[id] ?? local.status;
    final OrderStatus mergedStatus = localStatus.preferRemote(remote.status);
    _localStatus[id] = mergedStatus;
    // Status PATCH / RPC responses carry the row but not its embedded
    // `order_items`, so an empty list means "not returned", not "no items".
    // Keep the loaded lines or the order would suddenly count zero items.
    updated[index] = remote.copyWith(
      items: remote.hasItems ? remote.items : local.items,
      status: mergedStatus,
      statusChangedAt: statusTime ?? _statusTimes[id],
      deliveredAt: completion ?? _deliveryTimes[id],
    );
    _orders = List<Order>.unmodifiable(updated);
    notifyListeners();
    await _saveStatuses();
  }

  /// Replaces the order list.
  ///
  /// [authoritative] is set by a successful Supabase fetch: the server rows
  /// are then the single source of truth, so persisted local moves and cached
  /// timestamps are discarded. That is what lets a customer cancellation or
  /// an update from another device reach this app instead of being hidden by
  /// an old SharedPreferences override forever.
  ///
  /// Without [authoritative], known local statuses and delivery times are
  /// merged onto the rows. A saved-override load still in flight is discarded
  /// once an authoritative response arrives, so a slow disk read cannot
  /// resurrect a status the server just corrected.
  Future<void> setOrders(
    List<Order> orders, {
    bool authoritative = false,
  }) async {
    if (_sampleMode) return;
    _loadError = null;
    if (authoritative) {
      // A full seller-scoped fetch is authoritative, but keep local statuses
      // that are ahead of the remote row (e.g. test/demo local completion).
      _discardSavedOverrides = true;
      final Map<String, OrderStatus> nextStatus = <String, OrderStatus>{};
      final Map<String, DateTime> nextDelivery = <String, DateTime>{};
      final Map<String, DateTime> nextStatusTimes = <String, DateTime>{};
      _orders = List<Order>.unmodifiable(
        orders.map((Order order) {
          final OrderStatus? local = _localStatus[order.orderId];
          final DateTime? localDelivery = _deliveryTimes[order.orderId];
          final DateTime? localStatusTime = _statusTimes[order.orderId];
          final OrderStatus effective = local == null
              ? order.status
              : local.preferRemote(order.status);
          final bool keepLocal = local != null && effective != order.status;
          if (keepLocal) {
            nextStatus[order.orderId] = effective;
            if (localDelivery != null) nextDelivery[order.orderId] = localDelivery;
            if (localStatusTime != null) {
              nextStatusTimes[order.orderId] = localStatusTime;
            }
          }
          return keepLocal
              ? order.copyWith(
                  status: effective,
                  statusChangedAt: localStatusTime ?? order.statusChangedAt,
                  deliveredAt: order.deliveredAt ?? localDelivery,
                )
              : order;
        }),
      );
      _localStatus
        ..clear()
        ..addAll(nextStatus);
      _deliveryTimes
        ..clear()
        ..addAll(nextDelivery);
      _statusTimes
        ..clear()
        ..addAll(nextStatusTimes);
    } else {
      _orders = List<Order>.unmodifiable(
        orders.map((Order order) {
          final savedStatus = _localStatus[order.orderId];
          final savedTime = _deliveryTimes[order.orderId];
          final savedStatusTime = _statusTimes[order.orderId];
          if (savedStatus == null &&
              savedTime == null &&
              savedStatusTime == null) {
            return order;
          }
          final OrderStatus effective = savedStatus == null
              ? order.status
              : savedStatus.preferRemote(order.status);
          if (savedStatus != null) _localStatus[order.orderId] = effective;
          return order.copyWith(
            status: effective,
            statusChangedAt: _mergedStatusTime(
              order,
              savedStatus,
              savedStatusTime,
            ),
            deliveredAt: order.deliveredAt ?? savedTime,
          );
        }),
      );
    }
    notifyListeners();
    if (authoritative) {
      // Persist the cleared overrides so the next cold start cannot show a
      // status the server already corrected. Fire-and-forget: the in-memory
      // list is already authoritative and must not wait on disk.
      unawaited(_saveStatuses());
    }
  }

  /// Enters the explicitly labelled sample-order mode.
  ///
  /// The rows and every status move live in a separate in-memory state. Real
  /// orders, saved overrides and notifications are untouched, and no sample
  /// code can reach Supabase.
  void enterSampleMode(List<Order> orders) {
    _sampleMode = true;
    _isLoading = false;
    _loadError = null;
    _sampleOrders = List<Order>.unmodifiable(orders);
    _sampleStatus.clear();
    _sampleDeliveryTimes.clear();
    _sampleStatusTimes.clear();
    _feed.clear();
    notifyListeners();
  }

  /// Leaves sample mode and drops its in-memory moves. The caller should
  /// refresh the real seller orders afterwards.
  void exitSampleMode() {
    if (!_sampleMode) return;
    _sampleMode = false;
    _sampleOrders = const <Order>[];
    _sampleStatus.clear();
    _sampleDeliveryTimes.clear();
    _sampleStatusTimes.clear();
    _feed.clear();
    notifyListeners();
  }

  Future<void> addOrder(Order order) async {
    if (_sampleMode) return;
    _loadError = null;
    final savedStatus = _localStatus[order.orderId];
    final savedTime = _deliveryTimes[order.orderId];
    final savedStatusTime = _statusTimes[order.orderId];
    final OrderStatus? effective = savedStatus?.preferRemote(order.status);
    if (effective != null) _localStatus[order.orderId] = effective;
    final Order orderToAdd =
        savedStatus == null && savedTime == null && savedStatusTime == null
        ? order
        : order.copyWith(
            status: effective ?? order.status,
            statusChangedAt: _mergedStatusTime(
              order,
              savedStatus,
              savedStatusTime,
            ),
            deliveredAt: order.deliveredAt ?? savedTime,
          );
    _orders = <Order>[
      orderToAdd,
      for (final Order existing in _orders)
        if (existing.orderId != orderToAdd.orderId) existing,
    ];
    notifyListeners();
    await _saveStatuses();
  }

  Future<void> clear() async {
    // Stop an in-flight prefs read here, not just by clearing the maps: the
    // read could otherwise finish after this method and repopulate the store
    // for a signed-out user.
    _discardSavedOverrides = true;
    _sampleMode = false;
    _orders = <Order>[];
    _sampleOrders = <Order>[];
    _feed.clear();
    _localStatus.clear();
    _deliveryTimes.clear();
    _statusTimes.clear();
    _sampleStatus.clear();
    _sampleDeliveryTimes.clear();
    _sampleStatusTimes.clear();
    _loadError = null;
    notifyListeners();
    // Best-effort erase: the in-memory state is already cleared even when
    // the prefs plugin is unavailable (e.g. under widget tests).
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_statusStorageKey);
      await prefs.remove(_deliveryTimeStorageKey);
      await prefs.remove(_statusTimeStorageKey);
    } catch (_) {
      // Nothing to erase.
    }
  }

  void setLoading(bool loading) {
    if (_isLoading != loading) {
      _isLoading = loading;
      notifyListeners();
    }
  }

  /// Reports a failed load so count surfaces can show an unavailable state
  /// instead of inventing numbers. A later successful [setOrders] or
  /// [addOrder] clears it, as does an explicit retry.
  void setLoadError(String? message) {
    final String? normalized = message?.trim().isEmpty ?? true
        ? null
        : message!.trim();
    if (_loadError == normalized) return;
    _loadError = normalized;
    notifyListeners();
  }
}
