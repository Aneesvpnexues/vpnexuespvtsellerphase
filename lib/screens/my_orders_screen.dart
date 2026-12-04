
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/currency.dart';
import '../data/demo_orders.dart';
import '../data/order_store.dart';
import '../data/seller_order_repository.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/design_canvas.dart';
import '../widgets/hover_press.dart';
import '../widgets/order_item_image.dart';
import '../widgets/page_header.dart';
import 'order_details_screen.dart';

class MyOrdersScreen extends StatefulWidget {
  const MyOrdersScreen({super.key, this.focusOrderIds, this.focusStatus});

  static const double designWidth = 412;
  static const double designHeight = 1154;
  static const double trimTop = 49;

  /// Set when opened from a notification: show only these order ids when
  /// present. Falls back to the status filter when no ids were supplied.
  final List<String>? focusOrderIds;

  /// Status of the notification that opened this list (e.g. pending "new"
  /// orders). Ids take precedence; the status is the reliable fallback.
  final OrderStatus? focusStatus;

  @override
  State<MyOrdersScreen> createState() => _MyOrdersScreenState();
}

class _MyOrdersScreenState extends State<MyOrdersScreen> {
  _OrderFilter _filter = _OrderFilter.all;
  _OrderSort _sort = _OrderSort.newest;
  late final Set<String> _focusOrderIds;
  late final OrderStatus? _focusStatus;

  final TextEditingController _searchController =
      TextEditingController();

  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _focusOrderIds = Set<String>.from(widget.focusOrderIds ?? const <String>[]);
    _focusStatus = widget.focusStatus;
    if (_focusStatus != null) {
      _filter = _filterForStatus(_focusStatus);
    }
    OrderStore.instance.addListener(_onOrdersChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncOrdersToStore();
        _refreshFromSupabase();
      }
    });
  }

  @override
  void dispose() {
    OrderStore.instance.removeListener(_onOrdersChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onOrdersChanged() {
    if (mounted) {
      setState(() {});
      _syncOrdersToStore();
    }
  }

  /// Maps a status carried by a notification to the matching tab, so a
  /// "new orders" tap cannot land on accepted or delivered orders.
  _OrderFilter _filterForStatus(OrderStatus? status) => switch (status) {
    OrderStatus.pending => _OrderFilter.pending,
    OrderStatus.accepted => _OrderFilter.active,
    OrderStatus.confirmed => _OrderFilter.confirmed,
    _ => _OrderFilter.all,
  };

  /// Loads the orders this screen lists: the sample catalog first (so the
  /// list is never blank), then Supabase. Mirrors `_refreshFromSupabase` on
  /// My Products — a failure keeps whatever is already on screen.
  Future<void> _refreshFromSupabase() async {
    try {
      await SellerOrderRepository().refresh(OrderStore.instance);
    } catch (_) {
      // Offline or backend unreachable — the list already holds whatever
      // the repository restored.
    }
  }

  /// Updates search results immediately while typing.
  void _onSearchChanged(String value) {
    setState(() {
      _searchQuery = value.trim().toLowerCase();
    });
  }

  /// Clears the current search.
  void _clearSearch() {
    _searchController.clear();

    setState(() {
      _searchQuery = '';
    });
  }

  String _statusOf(_Order order) =>
      (OrderStore.instance.statusFor(order.orderId) ?? order.order.status)
          .label;

  /// Every loaded order, projected onto the row view-model.
  ///
  /// This is the *only* list the page renders, and each row derives its item
  /// count, thumbnails and total from that order's own item lines — the same
  /// lines Order Details renders — so the two screens cannot disagree
  /// (BUG-015).
  List<_Order> get _orders => <_Order>[
    for (final Order order in OrderStore.instance.orders) _Order(order),
  ];

  /// Publishes the orders this screen actually shows (with the persisted
  /// status moves applied) as the single source for dashboard and
  /// notification counts. No separate counter is kept.
  void _syncOrdersToStore() {
    OrderStore.instance.setFeed(<OrderSummary>[
      for (final _Order order in _orders)
        OrderSummary(
          orderId: order.orderId,
          status: OrderStatus.parseLabel(_statusOf(order)),
        ),
    ]);
  }

  /// Notification focus: exact ids win, otherwise the status is the filter.
  bool _matchesFocus(_Order order) {
    if (_focusOrderIds.isNotEmpty && !_focusOrderIds.contains(order.orderId)) {
      return false;
    }
    if (_focusStatus != null &&
        OrderStatus.parseLabel(_statusOf(order)) != _focusStatus) {
      return false;
    }
    return true;
  }

  void _seedDemoOrdersIfNeeded() {
    if (OrderStore.instance.orders.isNotEmpty) return;
    final DateTime now = DateTime.now();
    final List<Order> demoOrders = <Order>[
      for (int i = 0; i < _orders.length; i++)
        _demoToStoreOrder(_orders[i], i, now),
    ];
    OrderStore.instance.setOrders(demoOrders);
  }

  Order _demoToStoreOrder(_Order order, int index, DateTime now) {
    final OrderStatus status = OrderStatus.parseLabel(order.status);
    final DateTime createdAt = now.subtract(Duration(days: index));
    return Order(
      id: index + 1,
      orderId: order.orderId,
      buyerId: 'demo-buyer-$index',
      sellerId: 'demo-seller',
      totalAmount: order.amount.toDouble(),
      deliveryCharges: 0,
      status: status,
      pickupType: PickupType.buyerPickup,
      createdAt: createdAt,
      updatedAt: createdAt,
      buyerName: order.store,
    );
  }

  /// Checks whether an order matches the search query.
  ///
  /// Searches across:
  /// - Store name
  /// - Order ID
  /// - Order number without #
  /// - Date
  /// - Number of items
  /// - Order status
  /// - Price
  bool _matchesSearch(_Order order) {
    if (_searchQuery.isEmpty) return true;

    final searchableText = [
      order.store,
      order.orderId,
      order.orderId.replaceAll('#', ''),
      order.date,
      order.createdLabel,
      order.items,
      order.price,
      order.amount.toString(),
      _statusOf(order),
      order.recency.toString(),
    ].join(' ').toLowerCase();

    return searchableText.contains(_searchQuery);
  }

  /// Returns orders matching both the selected tab and search query.
  List<_Order> get _visibleOrders {
    final indexed = <(int, _Order)>[
      for (final (index, order) in _orders.indexed)
        if (_matchesFocus(order) &&
            _filter.matches(_statusOf(order)) &&
            _matchesSearch(order))
          (index, order),
    ];

    indexed.sort((a, b) {
      final comparison = switch (_sort) {
        _OrderSort.newest =>
          b.$2.recency.compareTo(a.$2.recency),
        _OrderSort.oldest =>
          a.$2.recency.compareTo(b.$2.recency),
        _OrderSort.priceHigh =>
          b.$2.amount.compareTo(a.$2.amount),
        _OrderSort.priceLow =>
          a.$2.amount.compareTo(b.$2.amount),
      };

      return comparison == 0
          ? a.$1.compareTo(b.$1)
          : comparison;
    });

    return [for (final (_, order) in indexed) order];
  }

  void _selectFilter(_OrderFilter filter) {
    if (_filter == filter) return;

    setState(() {
      _filter = filter;
    });
  }

  Future<void> _showSortOptions() async {
    final selected = await showModalBottomSheet<_OrderSort>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (_) => _SortSheet(selected: _sort),
    );

    if (selected != null && mounted) {
      setState(() {
        _sort = selected;
      });
    }
  }

  void _openOrder(_Order order) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(
          name: AppRoutes.orderDetails,
        ),
        builder: (_) => OrderDetailsScreen(
          orderId: order.orderId,
          initialStatus: OrderStatus.parseLabel(
            _statusOf(order),
          ),
        ),
      ),
    );
  }

  /// Creates a local delivery order with real coordinates so the whole
  /// seller → delivery-partner → handover flow can be tested without a
  /// buyer-created order in the shared database.
  Future<void> _createTestOrder() async {
    final DateTime now = DateTime.now();
    final String suffix = now.millisecondsSinceEpoch.toString();
    final String orderId =
        '#NXT${suffix.substring(suffix.length - 6)}';
    final Order order = Order(
      id: now.millisecondsSinceEpoch,
      orderId: orderId,
      buyerId: 'test-buyer-$suffix',
      // A stable non-empty id keeps the dispatch payload valid even when the
      // seller is signed in through a local/dev session.
      sellerId: 'seller-app-test',
      totalAmount: 349,
      deliveryCharges: 29,
      status: OrderStatus.pending,
      pickupType: PickupType.delivery,
      buyerNote: 'Sample test order created from the seller app.',
      buyerName: 'Test Customer',
      buyerLocation: 'Anna Nagar, Chennai',
      buyerPhone: '+919876543210',
      buyerLatitude: 13.0850,
      buyerLongitude: 80.2101,
      createdAt: now,
      updatedAt: now,
      items: <OrderItem>[
        OrderItem(
          id: 1,
          orderId: 1,
          productId: 1,
          quantity: 2,
          unit: 'kg',
          rate: 160,
          totalPrice: 320,
          productName: 'Sample Tomatoes',
          imageUrl: DemoOrders.tomatoes,
        ),
      ],
    );

    await OrderStore.instance.addOrder(order);
    if (!mounted) return;
    setState(() {
      _filter = _OrderFilter.all;
      _searchQuery = '';
      _searchController.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Test order created. Slide to accept to send it to the delivery '
          'partner.',
        ),
      ),
    );
    _openOrder(_Order(order));
  }

  @override
  Widget build(BuildContext context) {
    final orders = _visibleOrders;
    // The artboard grows with the row count so orders past the design
    // height scroll into view instead of being clipped away.
    final double contentHeight = math.max(
      MyOrdersScreen.designHeight,
      orders.isEmpty ? MyOrdersScreen.designHeight : 241 + orders.length * 166.0 + 40,
    );

    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(
              child: DesignCanvas(
                designWidth: MyOrdersScreen.designWidth,
                designHeight: contentHeight,
                trimTop: MyOrdersScreen.trimTop,
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: 73,
                      child: PageHeader(
                        title: AppStrings.trOf(
                          context,
                          'My Orders',
                        ),
                        backButtonKey:
                            const ValueKey<String>(
                          'my-orders-back',
                        ),
                        titleKey: const ValueKey<String>(
                          'my-orders-title',
                        ),
                        onBack: () => goToHome(context),
                      ),
                    ),

                    // Search and sort controls.
                    Positioned(
                      left: 22,
                      top: 122,
                      child: _SearchSort(
                        controller: _searchController,
                        onSearchChanged: _onSearchChanged,
                        onClearSearch: _clearSearch,
                        onSortTap: _showSortOptions,
                      ),
                    ),

                    // Order status tabs.
                    Positioned(
                      left: 22,
                      top: 181,
                      child: _OrderTabs(
                        selected: _filter,
                        onSelected: _selectFilter,
                      ),
                    ),

                    // Order cards.
                    for (var i = 0; i < orders.length; i++)
                      Positioned(
                        left: 22,
                        top: 241 + i * 166.0,
                        child: _OrderBlock(
                          store: orders[i].store,
                          orderId: orders[i].orderId,
                          date: orders[i].date,
                          iconBg: orders[i].iconBg,
                          iconColor: orders[i].iconColor,
                          items: orders[i].items,
                          thumbImages: orders[i].thumbImages,
                          extra: orders[i].extra,
                          price: orders[i].price,
                          status: _statusOf(orders[i]),
                          onTap: () => _openOrder(orders[i]),
                        ),
                      ),

                    // Empty search/filter result.
                    if (orders.isEmpty)
                      Positioned(
                        left: 22,
                        top: 275,
                        width: 368,
                        child: Center(
                          child: Column(
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                size: 42,
                                color: AppColors.tabGray,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _searchQuery.isNotEmpty
                                    ? 'No orders found'
                                    : 'No orders available',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                _searchQuery.isNotEmpty
                                    ? 'Try another order name or number.'
                                    : 'There are no orders in this category.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.tabGray,
                                ),
                              ),
                              if (_searchQuery.isNotEmpty)
                                TextButton(
                                  onPressed: _clearSearch,
                                  child: const Text(
                                    'Clear search',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // Test-order shortcut: floats above the bottom navigation so the
            // seller can create a delivery order on any device.
            Positioned(
              right: 18,
              bottom: 96,
              child: FloatingActionButton.extended(
                heroTag: 'seller-test-order',
                onPressed: _createTestOrder,
                backgroundColor: AppColors.darkCard,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Test order'),
              ),
            ),

            // Bottom navigation.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: PinnedBottomNav(
                selectedIndex: 2,
                onHomeTap: () => goToHome(context),
                onProductsTap: () => goToProducts(context),
                onAddTap: () => goToAddProduct(context),
                onOrdersTap: () => goToOrders(context),
                onProfileTap: () => goToProfile(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One order in the list — a thin projection over the stored [Order].
///
/// Nothing here is authored data: every field is derived from the order the
/// store holds, so the count on this row is by construction the same count
/// Order Details renders (BUG-015).
class _Order {
  _Order(this.order) {
    final Color tile = _tileColors[_tileIndex(order.orderId)];
    iconBg = tile;
    iconColor =
        tile == AppColors.darkCard ? Colors.white : const Color(0xFF5A4A1A);
  }

  final Order order;

  /// Tile colours cycled by order id, so the list keeps its varied look
  /// without any particular order being special-cased.
  static const List<Color> _tileColors = <Color>[
    AppColors.orderYellowBg,
    AppColors.orderBlueBg,
    AppColors.darkCard,
    AppColors.attentionRedBg,
    AppColors.orderPurpleBg,
  ];

  static int _tileIndex(String orderId) {
    if (orderId.isEmpty) return 0;
    int hash = 0;
    for (final int unit in orderId.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return hash % _tileColors.length;
  }

  late final Color iconBg;
  late final Color iconColor;

  String get store =>
      (order.buyerName?.isNotEmpty ?? false) ? order.buyerName! : order.buyerId;

  String get orderId => order.orderId;

  /// Same timestamp and timezone handling as Order Details (BUG-019):
  /// completed orders show the completion instant, everything else shows
  /// `createdAt`, rendered once through [DemoOrders.formatDateTime].
  String get date {
    final OrderStore store = OrderStore.instance;
    final OrderStatus status =
        store.statusFor(order.orderId) ?? order.status;
    final DateTime? timestamp = store.displayTimestampFor(order, status: status);
    return timestamp == null ? '' : DemoOrders.formatDateTime(timestamp);
  }

  /// Creation timestamp label, kept separate from [date] so searching still
  /// matches an order by when it was placed even when a completed order now
  /// displays its completion time instead.
  String get createdLabel => order.createdAt == null
      ? ''
      : DemoOrders.formatDateTime(order.createdAt!);

  /// Order number used by newest/oldest sorting (#NX4582 -> 4582); falls
  /// back to the creation instant for ids without digits.
  int get recency {
    final int digits =
        int.tryParse(orderId.replaceAll(RegExp(r'\D'), '')) ?? 0;
    if (digits != 0) return digits;
    return order.createdAt?.millisecondsSinceEpoch ?? 0;
  }

  /// Item count label — the order's own line count, the same number the
  /// Order Items card draws.
  String get items => '${order.itemCount} items';

  /// First three product photos, like the design tile.
  List<String> get thumbImages => <String>[
    for (final OrderItem item in order.items.take(3)) item.imageUrl ?? '',
  ];

  /// Overflow chip shown when the order has more than three products.
  String get extra =>
      order.itemCount > 3 ? '+${order.itemCount - 3}' : '';

  String get price => formatCurrency(order.finalTotal);

  double get amount => order.finalTotal;

  String get status => order.status.label;
}

enum _OrderFilter {
  all('All'),
  active('Active'),
  pending('Pending'),
  confirmed('Confirmed'),
  rejected('Rejected');

  const _OrderFilter(this.label);

  final String label;

  bool matches(String status) => switch (this) {
    _OrderFilter.all => status != 'Rejected',
    _OrderFilter.active => status == 'Accepted',
    _OrderFilter.pending => status == 'Pending',
    _OrderFilter.confirmed => status == 'Confirmed',
    _OrderFilter.rejected => status == 'Rejected',
  };
}

enum _OrderSort {
  newest('Newest first', Icons.south),
  oldest('Oldest first', Icons.north),
  priceHigh('Price: high to low', Icons.trending_down),
  priceLow('Price: low to high', Icons.trending_up);

  const _OrderSort(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Search and sorting controls.
class _SearchSort extends StatelessWidget {
  const _SearchSort({
    required this.controller,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onSortTap,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onSortTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 368,
      height: 45,
      child: Stack(
        children: [
          // Working search field.
          Positioned(
            left: 0,
            top: 0,
            child: Container(
              width: 253,
              height: 45,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.all(
                  Radius.circular(14),
                ),
              ),
              child: TextField(
                key: const ValueKey('order-search-field'),
                controller: controller,
                onChanged: onSearchChanged,
                textInputAction: TextInputAction.search,
                keyboardType: TextInputType.text,
                autocorrect: false,
                enableSuggestions: false,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
                cursorColor: AppColors.primary,
                decoration: InputDecoration(
                  hintText: AppStrings.trOf(
                    context,
                    'Search orders...',
                  ),
                  hintStyle: const TextStyle(
                    fontSize: 12,
                    color: Color(0x8A000000),
                    fontWeight: FontWeight.w400,
                  ),
                  prefixIcon: const Icon(
                    Icons.search,
                    size: 17,
                    color: Color(0x8A000000),
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 42,
                    minHeight: 45,
                  ),
                  suffixIcon: controller.text.isNotEmpty
                      ? IconButton(
                          key: const ValueKey(
                            'order-search-clear',
                          ),
                          onPressed: onClearSearch,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 35,
                            minHeight: 40,
                          ),
                          icon: const Icon(
                            Icons.close,
                            size: 16,
                            color: Color(0x8A000000),
                          ),
                        )
                      : null,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 0,
                  ),
                  isDense: true,
                ),
              ),
            ),
          ),

          // Sort button.
          Positioned(
            left: 260,
            top: 0,
            child: GestureDetector(
              key: const ValueKey('order-sort-button'),
              behavior: HitTestBehavior.opaque,
              onTap: onSortTap,
              child: HoverPress.button(
                child: Container(
                  width: 103,
                  height: 45,
                  decoration: const BoxDecoration(
                    color: AppColors.darkCard,
                    borderRadius: BorderRadius.all(
                      Radius.circular(14),
                    ),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.filter_list,
                          size: 14,
                          color: Colors.white,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Sort by',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down,
                          size: 12,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Order status tabs.
class _OrderTabs extends StatelessWidget {
  const _OrderTabs({
    required this.selected,
    required this.onSelected,
  });

  final _OrderFilter selected;
  final ValueChanged<_OrderFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    const double tabWidth = 72;
    final double pillLeft = 4 + selected.index * tabWidth;

    TextStyle styleFor(_OrderFilter filter) => TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: selected == filter
          ? AppColors.textPrimary
          : AppColors.tabGray,
    );


    return Container(
      width: 368,
      height: 45,
      decoration: const BoxDecoration(
        color: Color(0xB8E3F1CC),
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      child: Stack(
        children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            left: pillLeft,
            top: 4,
            width: tabWidth,
            height: 37,
            child: Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.all(Radius.circular(23)),
              ),
            ),
          ),
          for (int i = 0; i < _OrderFilter.values.length; i++)
            Positioned(
              left: 4 + i * tabWidth,
              top: 0,
              width: tabWidth,
              height: 45,
              child: GestureDetector(
                key: ValueKey('order-filter-${_OrderFilter.values[i].name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelected(_OrderFilter.values[i]),
                child: HoverPress.chip(
                  child: Center(
                    child: Text(
                      AppStrings.trOf(context, _OrderFilter.values[i].label),
                      style: styleFor(_OrderFilter.values[i]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Sort options bottom sheet.
class _SortSheet extends StatelessWidget {
  const _SortSheet({required this.selected});

  final _OrderSort selected;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: const BoxDecoration(
                color: AppColors.fieldBorder,
                borderRadius: BorderRadius.all(
                  Radius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Text(
                  AppStrings.trOf(context, 'Sort by'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  key: const ValueKey('order-sort-close'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const HoverPress.icon(
                    child: Icon(Icons.close, size: 20),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 4),

            for (final option in _OrderSort.values)
              InkWell(
                key: ValueKey(
                  'order-sort-${option.name}',
                ),
                borderRadius: const BorderRadius.all(
                  Radius.circular(14),
                ),
                onTap: () => Navigator.of(context).pop(option),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 13,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        option.icon,
                        size: 18,
                        color: option == selected
                            ? AppColors.darkCard
                            : AppColors.tabGray,
                      ),
                      const SizedBox(width: 12),

                      Expanded(
                        child: Text(
                          AppStrings.trOf(
                            context,
                            option.label,
                          ),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: option == selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: option == selected
                                ? AppColors.darkCard
                                : AppColors.tabGray,
                          ),
                        ),
                      ),

                      if (option == selected)
                        const Icon(
                          Icons.check_circle,
                          size: 18,
                          color: AppColors.primary,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Individual order card.
class _OrderBlock extends StatelessWidget {
  const _OrderBlock({
    required this.store,
    required this.orderId,
    required this.date,
    required this.iconBg,
    this.iconColor = const Color(0xFF5A4A1A),
    required this.items,
    required this.thumbImages,
    required this.extra,
    required this.price,
    required this.status,
    required this.onTap,
  });

  final String store;
  final String orderId;
  final String date;
  final Color iconBg;
  final Color iconColor;
  final String items;
  final List<String> thumbImages;
  final String extra;
  final String price;
  final String status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 363,
        height: 154,
        child: Stack(
          children: [
            // Top card background.
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                width: 363,
                height: 69,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(24),
                  ),
                  border: Border.all(
                    color: const Color(0x12000000),
                  ),
                ),
              ),
            ),

            // Bottom card background.
            Positioned(
              left: 0,
              top: 69,
              child: Container(
                width: 363,
                height: 85,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(24),
                  ),
                  border: Border.all(
                    color: const Color(0x12000000),
                  ),
                ),
              ),
            ),

            // Left accent.
            Positioned(
              left: 1,
              top: 19,
              child: Container(
                width: 3,
                height: 31,
                decoration: const BoxDecoration(
                  color: AppColors.limeCard,
                  borderRadius: BorderRadius.all(
                    Radius.circular(2),
                  ),
                ),
              ),
            ),

            // Store icon.
            Positioned(
              left: 20,
              top: 16,
              child: Container(
                width: 35,
                height: 35,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(10),
                  ),
                ),
                child: Icon(
                  Icons.storefront_outlined,
                  size: 16,
                  color: iconColor,
                ),
              ),
            ),

            // Store name.
            Positioned(
              left: 65,
              top: 13,
              child: Text(
                store,
                style: AppTextStyles.orderStore,
              ),
            ),

            // Order ID and date.
            Positioned(
              left: 65,
              top: 31,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      orderId,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0x7A000000),
                      ),
                    ),
                    const SizedBox(width: 6),

                    Container(
                      width: 3,
                      height: 3,
                      decoration: const BoxDecoration(
                        color: Color(0x8F000000),
                        shape: BoxShape.circle,
                      ),
                    ),

                    const SizedBox(width: 6),

                    Text(
                      date,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0x7A000000),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Order status.
            Positioned(
              right: 11,
              top: 9,
              child: _OrderStatusPill(
                status: status,
              ),
            ),

            // Divider.
            Positioned(
              left: 20,
              top: 68,
              child: Container(
                width: 324,
                height: 1,
                color: const Color(0x1A000000),
              ),
            ),

            // Item count.
            Positioned(
              left: 20,
              top: 75,
              child: Text(
                AppStrings.trOf(context, items),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: Color(0x9E000000),
                ),
              ),
            ),

            // Product thumbnails.
            for (int i = 0; i < thumbImages.length; i++)
              Positioned(
                left: 20.0 + i * 52.0,
                top: 98,
                child: Container(
                  width: 46,
                  height: 46,
                  clipBehavior: Clip.antiAlias,
                  decoration: const BoxDecoration(
                    color: Color(0xFF7BAE5A),
                    borderRadius: BorderRadius.all(
                      Radius.circular(10),
                    ),
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: const BorderRadius.all(
                      Radius.circular(10),
                    ),
                    border: Border.all(
                      color: const Color(0x12000000),
                    ),
                  ),
                  child: OrderItemImage(
                    key: ValueKey<String>(
                      'order-thumb-$i',
                    ),
                    imageUrl: thumbImages[i],
                    width: 46,
                    height: 46,
                    fallback: const Icon(
                      Icons.eco_outlined,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),

            // Additional products count.
            if (extra.isNotEmpty)
              Positioned(
                left: 20.0 + thumbImages.length * 52.0,
                top: 98,
                child: Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.filterBg,
                    borderRadius: BorderRadius.all(
                      Radius.circular(10),
                    ),
                  ),
                  child: Text(
                    extra,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.darkCard,
                    ),
                  ),
                ),
              ),

            // Total price.
            Positioned(
              right: 12,
              top: 105,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    price,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    AppStrings.trOf(
                      context,
                      'Total Order',
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0x59000000),
                      height: 1.0,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Order status pill.
class _OrderStatusPill extends StatelessWidget {
  const _OrderStatusPill({
    required this.status,
  });

  final String status;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color dot;

    switch (status) {
      case 'Accepted':
        bg = AppColors.filterBg;
        dot = AppColors.primary;

      case 'Pending':
        bg = AppColors.outOfStockBg;
        dot = AppColors.attentionRed;

      case 'Confirmed':
        bg = const Color(0xFFE1EFFA);
        dot = const Color(0xFF1A73E8);

      case 'Rejected':
        bg = AppColors.attentionRedBg;
        dot = AppColors.attentionRed;

      default:
        bg = Colors.white;
        dot = AppColors.tabGray;
    }

    return Container(
      width: 73,
      height: 22,
      padding: const EdgeInsets.symmetric(
        horizontal: 6,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.all(
          Radius.circular(10),
        ),
        border: Border.all(
          color: const Color(0x12000000),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: dot,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              AppStrings.trOf(context, status),
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
