import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'wallet_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  /// `order_items.product_image` (same denormalisation, so one round trip
  /// renders the whole card). Null for rows written before that column
  /// existed — the UI then falls back to its placeholder tile.
  final String? imageUrl;

  /// What this line costs. `total_price` wins when the row carries one;
  /// quantity x rate is computed instead so a row whose total was never
  /// written still renders a correct price instead of `₹0`.
  double get lineTotal =>
      totalPrice != 0 ? totalPrice : quantity.toDouble() * rate;

  /// `"20 kg"` style quantity label used by the Order Items card.
  String get quantityLabel => unit.isEmpty ? '$quantity' : '$quantity $unit';

  factory OrderItem.fromJson(Map<String, dynamic> json) {
    final int quantity = _firstInt(json, const <String>['quantity', 'qty']) ?? 0;
    final double rate =
        _firstDouble(json, const <String>['rate', 'current_price', 'price']) ??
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
      unit: unit.isEmpty ? 'pieces' : unit,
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
    this.deliveredAt,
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

  /// When the order actually moved to Delivered. Written by the backend
  /// trigger on the status transition; the app only falls back to a local
  /// timestamp while offline (BUG-002).
  final DateTime? deliveredAt;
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

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: _parseNumericId(json['id']),
    orderId: json['order_id'] as String? ?? '',
    buyerId: json['buyer_id'] as String? ?? '',
    sellerId: json['seller_id'] as String? ?? '',
    totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0.0,
    // Buyer rows keep the customer app's `delivery_fee`; Seller rows use
    // `delivery_charges`. Read both so the same order totals render the same
    // in either app.
    deliveryCharges:
        _firstDouble(json, const <String>[
          'delivery_charges',
          'delivery_fee',
        ]) ??
        0.0,
    status: OrderStatus.parseStatus(json['status'] as String?),
    pickupType: _pickupTypeFromJson(json),
    expectedPickupDate: json['expected_pickup_date'] != null
        ? DateTime.parse(json['expected_pickup_date'])
        : null,
    buyerNote: json['buyer_note'] as String?,
    sellerNote: json['seller_note'] as String?,
    buyerPickupEnabled: json['buyer_pickup_enabled'] as bool? ?? true,
    deliveryEnabled:
        json['delivery_enabled'] as bool? ??
        (_pickupTypeFromJson(json) == PickupType.delivery),
    // Embedded `order_items(*)` rows — dropping these (as this parser used
    // to) is what made Order Details fall back to a fixed item list.
    items: <OrderItem>[
      for (final Object? raw in (json['order_items'] as List<dynamic>? ?? const <dynamic>[]))
        if (raw is Map<String, dynamic>) OrderItem.fromJson(raw),
    ],
    createdAt: json['created_at'] != null
        ? DateTime.parse(json['created_at'])
        : null,
    updatedAt: json['updated_at'] != null
        ? DateTime.parse(json['updated_at'])
        : null,
    deliveredAt: json['delivered_at'] != null
        ? DateTime.parse(json['delivered_at'] as String)
        : null,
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
    DateTime? deliveredAt,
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
    deliveredAt: deliveredAt ?? this.deliveredAt,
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

  List<Order> _orders = <Order>[];
  bool _isLoading = false;
  String? _loadError;
  Map<String, OrderStatus> _localStatus = <String, OrderStatus>{};
  Map<String, DateTime> _deliveryTimes = <String, DateTime>{};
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
  double deliveredSalesForPeriod(WalletPeriod? period) {
    final Map<String, Order> byId = <String, Order>{};
    for (final Order order in _orders) {
      if (order.orderId.isEmpty) continue;
      byId[order.orderId] = order;
    }
    double total = 0;
    for (final Order order in byId.values) {
      final OrderStatus status = _localStatus[order.orderId] ?? order.status;
      if (status != OrderStatus.delivered) continue;
      final DateTime? when = order.deliveredAt ?? order.updatedAt ?? order.createdAt;
      if (period != null) {
        if (when == null) {
          // include unknown timestamps
        } else {
          final DateTime now = DateTime.now();
          final DateTime local = when.toLocal();
          final bool inPeriod = switch (period) {
            WalletPeriod.week => !local.isBefore(DateTime(now.year, now.month, now.day - (now.weekday - 1))),
            WalletPeriod.month => local.year == now.year && local.month == now.month,
            WalletPeriod.year => local.year == now.year,
          };
          if (!inPeriod) continue;
        }
      }
      total += order.finalTotal;
    }
    return total;
  }

  OrderCounts get dashboardCounts => dashboardCountsForPeriod(null);

  /// Same as [dashboardCounts], but limited to orders created in [period].
  /// When [period] is null, all orders are included.
  OrderCounts dashboardCountsForPeriod(WalletPeriod? period) {
    final Map<String, OrderStatus> effective = <String, OrderStatus>{};
    final Map<String, DateTime?> createdAtById = <String, DateTime?>{};
    for (final OrderSummary entry in _feed) {
      if (entry.orderId.isEmpty) continue;
      effective.putIfAbsent(
        entry.orderId,
        () => _localStatus[entry.orderId] ?? entry.status,
      );
      createdAtById.putIfAbsent(entry.orderId, () => null);
    }
    for (final Order order in _orders) {
      if (order.orderId.isEmpty) continue;
      effective[order.orderId] = _localStatus[order.orderId] ?? order.status;
      createdAtById[order.orderId] =
          order.createdAt ?? createdAtById[order.orderId];
    }

    bool inPeriod(DateTime? createdAt) {
      if (period == null) return true;
      // If timestamp is missing, keep the order visible rather than dropping
      // real orders from counts.
      if (createdAt == null) return true;
      final DateTime now = DateTime.now();
      final DateTime local = createdAt.toLocal();
      switch (period) {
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

    int complete = 0;
    int progress = 0;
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
        case OrderStatusGroup.other:
          other++;
      }
    }
    return OrderCounts(
      total: total,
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

  /// Alias kept for the screens that already resolve orders by id.
  Order? orderById(String orderId) => orderForId(orderId);

  /// Whether anything has been loaded yet.
  bool get hasOrders => _orders.isNotEmpty;

  OrderStatus? statusFor(String orderId) => _localStatus[orderId];
  OrderStatus statusOf(
    String orderId, {
    OrderStatus fallback = OrderStatus.pending,
  }) => _localStatus[orderId] ?? fallback;

  /// Completion time captured for [orderId], when one has been recorded.
  DateTime? deliveredAtOf(String orderId) => _deliveryTimes[orderId];

  /// The single timestamp every order screen renders for [order], so My
  /// Orders and Order Details can never disagree (BUG-019, extending BUG-002).
  ///
  /// Completed (delivered) orders show *when the order was completed* — the
  /// authoritative backend `delivered_at`, then the locally captured
  /// completion time, then last update, then creation. Every other status
  /// shows `createdAt`. [status] lets callers pass the effective status they
  /// already resolved; otherwise the local override, then [Order.status], is
  /// used.
  ///
  /// The returned [DateTime] is handed back untouched — no UTC/local
  /// conversion happens here. Rendering converts exactly once with
  /// `DemoOrders.formatDateTime`, which uses the device's local timezone.
  DateTime? displayTimestampFor(Order order, {OrderStatus? status}) {
    final OrderStatus effective =
        status ?? _localStatus[order.orderId] ?? order.status;
    if (effective == OrderStatus.delivered) {
      return order.deliveredAt ??
          _deliveryTimes[order.orderId] ??
          order.updatedAt ??
          order.createdAt;
    }
    return order.createdAt;
  }

  Future<void> _loadSavedOverrides() async {
    await _loadSavedStatuses();
    await _loadSavedDeliveryTimes();
  }

  Future<void> _loadSavedStatuses() async {
    // Never let a missing/broken prefs store poison `_ready`: every writer
    // awaits it, and a rejected future here would surface as an unhandled
    // async error (notably under `flutter test`, where no plugin exists).
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_statusStorageKey);
      if (saved == null || saved.isEmpty) return;

      final decoded = Map<String, dynamic>.from(
        // Stored JSON is decoded below using dart:convert.
        jsonDecode(saved) as Map,
      );
      final Map<String, OrderStatus> loaded = decoded.map(
        (key, value) => MapEntry(key, OrderStatus.parseStatus(value as String?)),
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
    try {
      final prefs = await SharedPreferences.getInstance();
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
    } catch (_) {
      // Nothing to persist to — the in-memory override still applies.
    }
  }

  void _applyStatusesToOrders() {
    if (_orders.isEmpty ||
        (_localStatus.isEmpty && _deliveryTimes.isEmpty)) {
      return;
    }
    _orders = List<Order>.unmodifiable(
      _orders.map((order) {
        final savedStatus = _localStatus[order.orderId];
        final savedTime = _deliveryTimes[order.orderId];
        if (savedStatus == null && savedTime == null) return order;
        return order.copyWith(
          status: savedStatus ?? order.status,
          // A backend timestamp wins; the local one is the offline fallback.
          deliveredAt: order.deliveredAt ?? savedTime,
        );
      }),
    );
  }

  Future<void> markOrder(String orderId, OrderStatus status) async {
    if (orderId.isEmpty) return;
    if (_localStatus[orderId] == status) return;

    // In-memory move first: the UI listens for this, and it must never wait
    // on a prefs store that may be slow or unavailable (BUG-015 fix — the
    // order screens drive their status straight off this store).
    _localStatus[orderId] = status;
    final index = _orders.indexWhere((order) => order.orderId == orderId);
    if (index != -1) {
      final updated = List<Order>.of(_orders);
      updated[index] = updated[index].copyWith(status: status);
      _orders = List<Order>.unmodifiable(updated);
    }
    notifyListeners();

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
    if (_localStatus[orderId] == OrderStatus.delivered &&
        _deliveryTimes[orderId] != null) {
      return;
    }

    final DateTime utc = timestamp.toUtc();
    _localStatus[orderId] = OrderStatus.delivered;
    _deliveryTimes.putIfAbsent(orderId, () => utc);
    final DateTime completion = _deliveryTimes[orderId]!;

    final index = _orders.indexWhere((order) => order.orderId == orderId);
    if (index != -1) {
      final updated = List<Order>.of(_orders);
      updated[index] = updated[index].copyWith(
        status: OrderStatus.delivered,
        deliveredAt: completion,
        updatedAt: completion,
      );
      _orders = List<Order>.unmodifiable(updated);
    }
    notifyListeners();
    await _saveStatuses();
  }

  /// Replaces a loaded order with the row returned by the backend, keeping
  /// the server-generated delivery time as the display source of truth.
  Future<void> applyRemoteOrder(Order remote) async {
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
    _localStatus[id] = remote.status;

    final List<Order> updated = List<Order>.of(_orders);
    updated[index] = remote.copyWith(
      status: _localStatus[id],
      deliveredAt: completion,
    );
    _orders = List<Order>.unmodifiable(updated);
    notifyListeners();
    await _saveStatuses();
  }

  /// Replaces the order list. Applies whatever statuses and delivery times
  /// are known so far; values still loading from disk are applied by
  /// [_loadSavedOverrides] via [_applyStatusesToOrders] when they arrive.
  Future<void> setOrders(List<Order> orders) async {
    _loadError = null;
    _orders = List<Order>.unmodifiable(
      orders.map((Order order) {
        final savedStatus = _localStatus[order.orderId];
        final savedTime = _deliveryTimes[order.orderId];
        if (savedStatus == null && savedTime == null) return order;
        return order.copyWith(
          status: savedStatus ?? order.status,
          deliveredAt: order.deliveredAt ?? savedTime,
        );
      }),
    );
    notifyListeners();
  }

  Future<void> addOrder(Order order) async {
    _loadError = null;
    final savedStatus = _localStatus[order.orderId];
    final savedTime = _deliveryTimes[order.orderId];
    final Order orderToAdd = savedStatus == null && savedTime == null
        ? order
        : order.copyWith(
            status: savedStatus ?? order.status,
            deliveredAt: order.deliveredAt ?? savedTime,
          );
    _orders = <Order>[orderToAdd, ..._orders];
    notifyListeners();
    await _saveStatuses();
  }

  Future<void> clear() async {
    _orders = <Order>[];
    _feed.clear();
    _localStatus.clear();
    _deliveryTimes.clear();
    _loadError = null;
    notifyListeners();
    // Best-effort erase: the in-memory state is already cleared even when
    // the prefs plugin is unavailable (e.g. under widget tests).
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_statusStorageKey);
      await prefs.remove(_deliveryTimeStorageKey);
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
