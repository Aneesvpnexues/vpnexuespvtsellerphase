import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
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

  factory OrderItem.fromJson(Map<String, dynamic> json) => OrderItem(
    id: _parseNumericId(json['id']),
    orderId: _parseNumericId(json['order_id']),
    productId: _parseNumericId(json['product_id']),
    quantity: json['quantity'] as int? ?? 0,
    unit: json['unit'] as String? ?? 'kg',
    rate: (json['rate'] as num?)?.toDouble() ?? 0.0,
    totalPrice: (json['total_price'] as num?)?.toDouble() ?? 0.0,
    productName: json['product_name'] as String? ?? '',
    imageUrl: (json['product_image'] as String?)?.trim().isEmpty ?? true
        ? null
        : (json['product_image'] as String).trim(),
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
    this.statusChangedAt,
    this.deliveredAt,
    this.buyerName,
    this.buyerLocation,
    this.buyerPhone,
    this.buyerType,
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
  final String? buyerName;
  final String? buyerLocation;
  final String? buyerPhone;

  /// Buyer category badge ("Retailer", "Mess", …). Optional: the `orders`
  /// table does not carry it, so screens fall back to a neutral default.
  final String? buyerType;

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
    // Embedded `order_items(*)` rows — dropping these (as this parser used
    // to) is what made Order Details fall back to a fixed item list.
    items: <OrderItem>[
      for (final Object? raw
          in (json['order_items'] as List<dynamic>? ?? const <dynamic>[]))
        if (raw is Map<String, dynamic>) OrderItem.fromJson(raw),
    ],
    createdAt: json['created_at'] != null
        ? DateTime.parse(json['created_at'])
        : null,
    updatedAt: json['updated_at'] != null
        ? DateTime.parse(json['updated_at'])
        : null,
    statusChangedAt: json['status_changed_at'] != null
        ? DateTime.parse(json['status_changed_at'] as String)
        : null,
    deliveredAt: json['delivered_at'] != null
        ? DateTime.parse(json['delivered_at'] as String)
        : null,
    buyerName: json['buyer_name'] as String?,
    buyerLocation: json['buyer_location'] as String?,
    buyerPhone: json['buyer_phone'] as String?,
    buyerType: json['buyer_type'] as String?,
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
    DateTime? statusChangedAt,
    DateTime? deliveredAt,
    String? buyerName,
    String? buyerLocation,
    String? buyerPhone,
    String? buyerType,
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
    buyerName: buyerName ?? this.buyerName,
    buyerLocation: buyerLocation ?? this.buyerLocation,
    buyerPhone: buyerPhone ?? this.buyerPhone,
    buyerType: buyerType ?? this.buyerType,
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

  /// Set once an authoritative fetch (or a logout clear) has replaced local
  /// state. The saved-override load may still be in flight; this flag makes
  /// its continuation a no-op so old SharedPreferences values cannot reappear
  /// after the server has already answered.
  bool _discardSavedOverrides = false;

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

  /// Local instant captured for the current status of [orderId], when known.
  DateTime? statusChangedAtOf(String orderId) => _statusTimes[orderId];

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
  /// `DemoOrders.formatDateTime`, which uses the device's local timezone.
  DateTime? displayTimestampFor(Order order, {OrderStatus? status}) {
    final OrderStatus effective =
        status ?? _localStatus[order.orderId] ?? order.status;
    final DateTime? statusTime =
        order.statusChangedAt ?? _statusTimes[order.orderId];
    if (effective == OrderStatus.pending) {
      return order.createdAt ?? statusTime;
    }
    if (effective == OrderStatus.delivered) {
      return order.deliveredAt ??
          _deliveryTimes[order.orderId] ??
          statusTime ??
          order.updatedAt ??
          order.createdAt;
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
        return order.copyWith(
          status: savedStatus ?? order.status,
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

    final int index = _orders.indexWhere((order) => order.orderId == orderId);
    final OrderStatus? current =
        _localStatus[orderId] ?? (index != -1 ? _orders[index].status : null);
    if (current == status) return;

    final DateTime utc = (at ?? DateTime.now()).toUtc();

    // In-memory move first: the UI listens for this, and it must never wait
    // on a prefs store that may be slow or unavailable (BUG-015 fix — the
    // order screens drive their status straight off this store).
    _localStatus[orderId] = status;
    _statusTimes[orderId] = utc;
    if (index != -1) {
      final updated = List<Order>.of(_orders);
      updated[index] = updated[index].copyWith(
        status: status,
        statusChangedAt: utc,
      );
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
    _statusTimes[orderId] = utc;
    final DateTime completion = _deliveryTimes[orderId]!;

    final index = _orders.indexWhere((order) => order.orderId == orderId);
    if (index != -1) {
      final updated = List<Order>.of(_orders);
      updated[index] = updated[index].copyWith(
        status: OrderStatus.delivered,
        statusChangedAt: utc,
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

    // The backend's own status instant wins; the local stamp is the offline
    // fallback when the response predates migration 029.
    DateTime? statusTime = remote.statusChangedAt?.toUtc();
    if (statusTime != null) {
      _statusTimes[id] = statusTime;
    } else {
      statusTime = _statusTimes[id];
    }
    _localStatus[id] = remote.status;

    final List<Order> updated = List<Order>.of(_orders);
    final Order local = _orders[index];
    // Status PATCH / RPC responses carry the row but not its embedded
    // `order_items`, so an empty list means "not returned", not "no items".
    // Keep the loaded lines or the order would suddenly count zero items.
    updated[index] = remote.copyWith(
      items: remote.hasItems ? remote.items : local.items,
      status: _localStatus[id],
      statusChangedAt: statusTime,
      deliveredAt: completion,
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
  /// Without [authoritative] (the demo catalog and offline seed), whatever
  /// statuses and delivery times are already known are merged onto the rows.
  /// A saved-override load that is still in flight is discarded by
  /// [_discardSavedOverrides] once an authoritative response has arrived, so
  /// a slow disk read cannot resurrect a status the server just corrected.
  Future<void> setOrders(
    List<Order> orders, {
    bool authoritative = false,
  }) async {
    _loadError = null;
    if (authoritative) {
      // A full seller-scoped fetch is authoritative even when it returns an
      // empty list: stale local moves and demo rows must not outlive it.
      _discardSavedOverrides = true;
      _localStatus.clear();
      _deliveryTimes.clear();
      _statusTimes.clear();
      _orders = List<Order>.unmodifiable(orders);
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
          return order.copyWith(
            status: savedStatus ?? order.status,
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

  Future<void> addOrder(Order order) async {
    _loadError = null;
    final savedStatus = _localStatus[order.orderId];
    final savedTime = _deliveryTimes[order.orderId];
    final savedStatusTime = _statusTimes[order.orderId];
    final Order orderToAdd =
        savedStatus == null && savedTime == null && savedStatusTime == null
        ? order
        : order.copyWith(
            status: savedStatus ?? order.status,
            statusChangedAt: _mergedStatusTime(
              order,
              savedStatus,
              savedStatusTime,
            ),
            deliveredAt: order.deliveredAt ?? savedTime,
          );
    _orders = <Order>[orderToAdd, ..._orders];
    notifyListeners();
    await _saveStatuses();
  }

  Future<void> clear() async {
    // Stop an in-flight prefs read here, not just by clearing the maps: the
    // read could otherwise finish after this method and repopulate the store
    // for a signed-out user.
    _discardSavedOverrides = true;
    _orders = <Order>[];
    _feed.clear();
    _localStatus.clear();
    _deliveryTimes.clear();
    _statusTimes.clear();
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
