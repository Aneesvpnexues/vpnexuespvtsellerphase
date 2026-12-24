import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/currency.dart';
import '../data/demo_orders.dart';
import '../data/order_filter.dart';
import '../data/order_date_format.dart';
import '../data/order_store.dart';
import '../data/seller_order_repository.dart';
import '../l10n/app_strings.dart';
import '../services/app_environment.dart';
import '../theme/app_colors.dart';
import '../widgets/app_navigation.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/design_canvas.dart';
import '../widgets/hover_press.dart';
import '../widgets/order_item_image.dart';
import 'order_details_screen.dart';


class MyOrdersScreen extends StatefulWidget {
  const MyOrdersScreen({
    super.key,
    this.focusOrderIds,
    this.focusStatus,
    this.initialStatus,
    this.initialFilter,
  });

  static const double designWidth = 412;
  static const double designHeight = 970;
  static const double trimTop = 49;

  /// Set when opened from a notification: show only these order ids when
  /// present. Falls back to the status filter when no ids were supplied.
  final List<String>? focusOrderIds;

  /// Status of the notification that opened this list (e.g. pending "new"
  /// orders). Ids take precedence; the status is the reliable fallback.
  final OrderStatus? focusStatus;

  /// Status whose tab should be selected when the screen opens normally
  /// (e.g. Home's Pending orders shortcut). Unlike [focusStatus] this never
  /// restricts the list, so newly arriving orders remain visible.
  final OrderStatus? initialStatus;

  /// Filter selected by a dashboard shortcut. Notification focus takes
  /// precedence when both are supplied.
  final OrderFilter? initialFilter;

  @override
  State<MyOrdersScreen> createState() => _MyOrdersScreenState();
}

class _MyOrdersScreenState extends State<MyOrdersScreen> {
  OrderFilter _filter = OrderFilter.all;
  _OrderSort _sort = _OrderSort.newest;
  late final PageController _pageController;
  late final Set<String> _focusOrderIds;
  OrderStatus? _focusStatus;

  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _focusOrderIds = Set<String>.from(widget.focusOrderIds ?? const <String>[]);
    _focusStatus = widget.focusStatus;
    final OrderStatus? openingStatus = _focusStatus ?? widget.initialStatus;
    if (_focusOrderIds.isNotEmpty || _focusStatus != null) {
      _filter = _filterForStatus(openingStatus);
    } else if (widget.initialFilter != null) {
      _filter = widget.initialFilter!;
    } else if (openingStatus != null) {
      _filter = _filterForStatus(openingStatus);
    }
    _pageController = PageController(initialPage: _filter.index);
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
    _pageController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onOrdersChanged() {
    if (mounted) {
      setState(() {});
      _syncOrdersToStore();
    }
  }

  /// Maps a status to the tab that owns it, so a "new orders" notification
  /// or Home shortcut cannot land on an unrelated category.
  OrderFilter _filterForStatus(OrderStatus? status) => switch (status) {
    OrderStatus.pending => OrderFilter.pending,
    OrderStatus.accepted || OrderStatus.confirmed => OrderFilter.active,
    OrderStatus.delivered => OrderFilter.completed,
    OrderStatus.rejected || OrderStatus.cancelled => OrderFilter.closed,
    null => OrderFilter.all,
  };

  /// Loads only this seller's backend orders unless sample mode is active.
  Future<void> _refreshFromSupabase() async {
    await SellerOrderRepository.instance.refresh(OrderStore.instance);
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

  OrderStatus _statusOf(_Order order) =>
      OrderStore.instance.statusFor(order.orderId) ?? order.order.status;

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
        if (!_isBrokenEmptyOrder(order))
          OrderSummary(orderId: order.orderId, status: _statusOf(order)),
    ]);
  }

  /// Notification focus: exact ids win, otherwise the status is the filter.
  /// A tab tap clears this focus (see [_selectFilter]).
  bool _matchesFocus(_Order order) {
    if (_focusOrderIds.isNotEmpty && !_focusOrderIds.contains(order.orderId)) {
      return false;
    }
    if (_focusStatus != null && _statusOf(order) != _focusStatus) {
      return false;
    }
    return true;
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
      order.order.items.map((OrderItem item) => item.productName).join(' '),
      order.price,
      order.amount.toString(),
      _statusOf(order).label,
      _statusOf(order).label,
      order.recency.toString(),
    ].join(' ').toLowerCase();

    return searchableText.contains(_searchQuery);
  }

  /// Returns orders matching both the selected tab and search query.
  List<_Order> get _visibleOrders => _visibleOrdersFor(_filter, applyFocus: true);

  bool _isBrokenEmptyOrder(_Order order) {
    // Hide orders that have no products/items.
    final Order? full = OrderStore.instance.orderById(order.orderId);
    final int itemCount = full?.itemCount ?? order.order.itemCount;
    return itemCount <= 0;
  }

  List<_Order> _visibleOrdersFor(OrderFilter filter, {bool applyFocus = false}) {
    final indexed = <(int, _Order)>[
      for (final (index, order) in _orders.indexed)
        if ((!applyFocus || _matchesFocus(order)) &&
            !_isBrokenEmptyOrder(order) &&
            filter.matches(_statusOf(order)) &&
            _matchesSearch(order))
          (index, order),
    ];

    indexed.sort((a, b) {
      final comparison = switch (_sort) {
        _OrderSort.newest => b.$2.recency.compareTo(a.$2.recency),
        _OrderSort.oldest => a.$2.recency.compareTo(b.$2.recency),
        _OrderSort.priceHigh => b.$2.amount.compareTo(a.$2.amount),
        _OrderSort.priceLow => a.$2.amount.compareTo(b.$2.amount),
      };

      if (comparison != 0) return comparison;

      if (filter == OrderFilter.all) {
        final int priority = _statusPriority(_statusOf(a.$2))
            .compareTo(_statusPriority(_statusOf(b.$2)));
        if (priority != 0) return priority;
      }

      return a.$1.compareTo(b.$1);
    });

    return [for (final (_, order) in indexed) order];
  }

  int _statusPriority(OrderStatus status) => switch (status) {
    OrderStatus.pending => 0,
    OrderStatus.accepted => 1,
    OrderStatus.confirmed => 2,
    OrderStatus.delivered => 3,
    OrderStatus.rejected => 4,
    OrderStatus.cancelled => 5,
  };

  void _selectFilter(OrderFilter filter) {
    final bool hasFocus = _focusOrderIds.isNotEmpty || _focusStatus != null;
    if (_filter == filter && !hasFocus) return;

    setState(() {
      _filter = filter;
      // A notification opens a focused slice of one category. Choosing a tab
      // is an explicit request for that category's full list, so the focus
      // must not keep every other tab empty.
      _focusOrderIds.clear();
      _focusStatus = null;
    });
    if (_pageController.hasClients && _pageController.page?.round() != filter.index) {
      _pageController.animateToPage(
        filter.index,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _onPageChanged(int index) {
    final filter = OrderFilter.values[index];
    if (filter == _filter && _focusOrderIds.isEmpty && _focusStatus == null) return;
    setState(() {
      _filter = filter;
      _focusOrderIds.clear();
      _focusStatus = null;
    });
  }

  Future<void> _showSortOptions() async {
    final selected = await showModalBottomSheet<_OrderSort>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SortSheet(selected: _sort),
    );

    if (selected != null && mounted) {
      setState(() {
        _sort = selected;
      });
    }
  }

  Future<void> _showFilterOptions() async {
    final Object? selected = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _FilterSheet(selected: _filter),
    );

    if (!mounted) return;
    if (selected is OrderFilter) {
      _selectFilter(selected);
    }
  }

  void _openOrder(_Order order) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: AppRoutes.orderDetails),
        builder: (_) => OrderDetailsScreen(orderId: order.orderId),
      ),
    );
  }

  /// Creates a local delivery order with real coordinates so the whole
  /// seller → delivery-partner → handover flow can be tested without a
  /// buyer-created order in the shared database.
  ///
  /// Ported from the `roshanth` branch. The order lives only in the local
  /// store; [SellerOrderRepository.refresh] keeps `#NXT` orders across a
  /// backend refresh so the test flow survives returning to this screen.
  Future<void> _createTestOrder() async {
    final DateTime now = DateTime.now();
    final String suffix = now.millisecondsSinceEpoch.toString();
    final String orderId = '#NXT${suffix.substring(suffix.length - 6)}';
    const String pickupCode = '4582';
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
      pickupCode: pickupCode == '1234' ? '4582' : pickupCode,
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

    // addOrder is a no-op while sample mode is active (it would silently
    // drop the new order and the details screen would then show "Order not
    // found"). Refresh no longer enters sample mode automatically, but
    // leave sample mode explicitly so the Test-order shortcut always works.
    if (OrderStore.instance.sampleMode) {
      OrderStore.instance.exitSampleMode();
    }
    // addOrder inserts into the store synchronously; only its status
    // persistence save is async, and that save is fire-and-forget by design
    // (see OrderStore._saveStatuses) — it must not block opening the order.
    unawaited(OrderStore.instance.addOrder(order));
    if (!mounted) return;
    setState(() {
      _filter = OrderFilter.all;
      _searchQuery = '';
      _searchController.clear();
    });
    _openOrder(_Order(order));
  }

  @override
  Widget build(BuildContext context) {
    final orders = _visibleOrders;
    final String? loadError = OrderStore.instance.loadError;
    final bool showStaleBanner = loadError != null && _orders.isNotEmpty;
    final double cardsTop = showStaleBanner ? 304 : 278;
    double cardsHeight = 0;
    for (final order in orders) {
      cardsHeight += order.cardHeight + 12;
    }
    if (cardsHeight > 0) cardsHeight -= 12;
    // Extra bottom room so the last card clears the fixed bottom nav and
    // optional "+ Test order" button (BUG-055).
    final double contentHeight = math.max(
      930,
      cardsTop + cardsHeight + (AppEnvironment.testOrderButtonEnabled ? 240 : 140),
    );

    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(
              bottom: MediaQuery.of(context).viewPadding.bottom,
              child: DesignCanvas(
                designWidth: MyOrdersScreen.designWidth,
                designHeight: contentHeight,
                trimTop: MyOrdersScreen.trimTop,
                child: Stack(
                  children: [
                    Positioned(
                      left: 22,
                      top: 73,
                      child: SizedBox(
                        width: 280,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppStrings.trOf(context, 'My Orders'),
                              key: const ValueKey<String>('my-orders-title'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 30,
                                height: 1.08,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              AppStrings.trOf(
                                context,
                                'Track and manage your orders',
                              ),
                              key: const ValueKey<String>('my-orders-subtitle'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.2,
                                fontWeight: FontWeight.w400,
                                color: AppColors.tabGray,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      right: 22,
                      top: 68,
                      width: 48,
                      height: 48,
                      child: Material(
                        color: AppColors.filterBg,
                        shape: const CircleBorder(),
                        child: IconButton(
                          key: const ValueKey<String>('order-filter-button'),
                          tooltip: 'Filter orders',
                          onPressed: _showFilterOptions,
                          icon: const Icon(
                            Icons.filter_list_rounded,
                            color: AppColors.darkCard,
                            size: 23,
                          ),
                        ),
                      ),
                    ),
                    if (showStaleBanner)
                      Positioned(
                        left: 22,
                        top: 264,
                        width: 368,
                        height: 22,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Could not refresh - showing last loaded orders',
                                key: const ValueKey<String>(
                                  'orders-stale-data-banner',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.attentionRed,
                                ),
                              ),
                            ),
                            TextButton(
                              key: const ValueKey<String>('orders-retry'),
                              onPressed: _refreshFromSupabase,
                              style: TextButton.styleFrom(
                                minimumSize: Size.zero,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Retry',
                                style: TextStyle(fontSize: 10),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // Search and sort controls.
                    Positioned(
                      left: 22,
                      top: 162,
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
                      top: 220,
                      child: _OrderTabs(
                        selected: _filter,
                        onSelected: _selectFilter,
                      ),
                    ),

                    // Order cards / empty state (PageView slide like profile).
                    Positioned(
                      left: 0,
                      right: 0,
                      top: cardsTop,
                      bottom: 0,
                      child: PageView.builder(
                        controller: _pageController,
                        itemCount: OrderFilter.values.length,
                        onPageChanged: _onPageChanged,
                        physics: const BouncingScrollPhysics(parent: PageScrollPhysics()),
                        itemBuilder: (context, index) {
                          final filter = OrderFilter.values[index];
                          final bool isCurrent = filter == _filter;
                          final pageOrders = _visibleOrdersFor(filter, applyFocus: isCurrent);
                          final List<Widget> pageCards = <Widget>[];
                          for (var i = 0; i < pageOrders.length; i++) {
                            final order = pageOrders[i];
                            pageCards.add(
                              Padding(
                                padding: EdgeInsets.only(bottom: i == pageOrders.length - 1 ? 0 : 12),
                                child: _OrderBlock(
                                  height: order.cardHeight,
                                  store: order.store,
                                  orderId: order.orderId,
                                  date: order.date,
                                  itemCount: order.order.itemCount,
                                  iconBg: order.iconBg,
                                  iconColor: order.iconColor,
                                  thumbImages: order.thumbImages,
                                  extra: order.extra,
                                  price: order.price,
                                  status: _statusOf(order),
                                  onTap: () => _openOrder(order),
                                ),
                              ),
                            );
                          }

                          if (pageOrders.isEmpty) {
                            final bool showLoadingState =
                                _searchQuery.isEmpty &&
                                OrderStore.instance.isLoading &&
                                _orders.isEmpty;
                            final bool showLoadErrorState =
                                loadError != null && _orders.isEmpty;
                            return RefreshIndicator(
                              key: ValueKey<String>('orders-empty-${filter.name}'),
                              color: AppColors.primary,
                              onRefresh: _refreshFromSupabase,
                              child: SingleChildScrollView(
                                physics: const AlwaysScrollableScrollPhysics(
                                  parent: BouncingScrollPhysics(),
                                ),
                                padding: const EdgeInsets.fromLTRB(
                                  22,
                                  28,
                                  22,
                                  140,
                                ),
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: Column(
                                    children: [
                                      if (showLoadingState)
                                        const SizedBox(
                                          width: 36,
                                          height: 36,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 3,
                                            color: AppColors.primary,
                                          ),
                                        )
                                      else
                                        Icon(
                                          _searchQuery.isNotEmpty
                                              ? Icons.search_off_rounded
                                              : showLoadErrorState
                                              ? Icons.cloud_off_rounded
                                              : Icons.inbox_outlined,
                                          size: 42,
                                          color: AppColors.tabGray,
                                        ),
                                      const SizedBox(height: 12),
                                      Text(
                                        _searchQuery.isNotEmpty
                                            ? 'No orders found'
                                            : showLoadingState
                                            ? 'Loading orders'
                                            : showLoadErrorState
                                            ? "Couldn't load orders"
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
                                            : showLoadingState
                                            ? "Fetching this seller's orders."
                                            : showLoadErrorState
                                            ? 'Check your connection and try again.'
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
                                          child: const Text('Clear search'),
                                        )
                                      else if (showLoadErrorState &&
                                          !showLoadingState)
                                        TextButton(
                                          onPressed: _refreshFromSupabase,
                                          child: const Text('Retry'),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }

                          return RefreshIndicator(
                            key: ValueKey<String>('orders-list-${filter.name}'),
                            color: AppColors.primary,
                            onRefresh: _refreshFromSupabase,
                            child: SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(
                                22,
                                0,
                                22,
                                AppEnvironment.testOrderButtonEnabled ? 240 : 140,
                              ),
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              child: Column(children: pageCards),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (AppEnvironment.testOrderButtonEnabled)
              Positioned(
                right: 20,
                bottom: 96 + MediaQuery.of(context).viewPadding.bottom,
                child: FloatingActionButton.extended(
                  key: const ValueKey<String>('create-test-order-button'),
                  onPressed: _createTestOrder,
                  backgroundColor: AppColors.darkCard,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.add),
                  label: const Text('Test order'),
                ),
              ),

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
  _Order(this.order);

  final Order order;

  Color get iconBg => AppColors.iconCircle;
  Color get iconColor => AppColors.iconDark;
  double get cardHeight {
    final double base = thumbImages.isEmpty ? 104 : 146;
    return date.isNotEmpty ? base : (thumbImages.isEmpty ? 90 : 132);
  }

  String get store =>
      (order.buyerName?.isNotEmpty ?? false) ? order.buyerName! : order.buyerId;

  String get orderId => order.orderId;

  /// Same timestamp and timezone handling as Order Details (BUG-019):
  /// completed orders show the completion instant, everything else shows
  /// `createdAt`, rendered once through [OrderDateFormat.formatDateTime].
  String get date {
    final OrderStore store = OrderStore.instance;
    final OrderStatus status = store.statusFor(order.orderId) ?? order.status;
    final DateTime? timestamp = store.displayTimestampFor(
      order,
      status: status,
    );
    return timestamp == null ? '' : OrderDateFormat.formatDateTime(timestamp);
  }

  /// Creation timestamp label, kept separate from [date] so searching still
  /// matches an order by when it was placed even when a completed order now
  /// displays its completion time instead.
  String get createdLabel => order.createdAt == null
      ? ''
      : OrderDateFormat.formatDateTime(order.createdAt!);

  /// Newest/oldest sorting uses the same timestamp shown on the card
  /// (created time, or completion time for delivered orders), so sort order
  /// matches the displayed date/time.
  int get recency {
    final OrderStore store = OrderStore.instance;
    final OrderStatus status = store.statusFor(order.orderId) ?? order.status;
    final DateTime? t =
        store.displayTimestampFor(order, status: status) ?? order.createdAt;
    if (t != null) return t.millisecondsSinceEpoch;
    return int.tryParse(orderId.replaceAll(RegExp(r'\D'), '')) ?? 0;
  }

  /// First three product photos, like the design tile.
  List<String> get thumbImages => <String>[
    for (final OrderItem item in order.items)
      if (item.displayImageUrl != null) item.displayImageUrl!,
  ].take(3).toList(growable: false);

  /// Overflow chip shown when more than three item lines have photos.
  String get extra {
    final int imageCount = order.items
        .where((OrderItem item) => item.imageUrl != null)
        .length;
    return imageCount > 3 ? '+${imageCount - 3}' : '';
  }

  String get price => formatCurrency(order.finalTotal);

  double get amount => order.finalTotal;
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
              width: 240,
              height: 45,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.all(Radius.circular(26)),
                border: Border.all(color: const Color(0x14000000)),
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
                  fontSize: 13,
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
                cursorColor: AppColors.primary,
                decoration: InputDecoration(
                  hintText: AppStrings.trOf(context, 'Search orders...'),
                  hintMaxLines: 1,
                  hintStyle: const TextStyle(
                    fontSize: 12,
                    color: Color(0x8A000000),
                    fontWeight: FontWeight.w400,
                  ),
                  prefixIcon: const Icon(
                    Icons.search,
                    size: 20,
                    color: Color(0x8A000000),
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 46,
                    minHeight: 45,
                  ),
                  suffixIcon: controller.text.isNotEmpty
                      ? IconButton(
                          key: const ValueKey('order-search-clear'),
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
            left: 248,
            top: 0,
            child: GestureDetector(
              key: const ValueKey('order-sort-button'),
              behavior: HitTestBehavior.opaque,
              onTap: onSortTap,
              child: HoverPress.button(
                child: Container(
                  width: 120,
                  height: 45,
                  decoration: const BoxDecoration(
                    color: AppColors.filterBg,
                    borderRadius: BorderRadius.all(Radius.circular(24)),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.filter_list,
                          size: 17,
                          color: AppColors.darkCard,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          AppStrings.trOf(context, 'Sort by'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.keyboard_arrow_down,
                          size: 16,
                          color: AppColors.darkCard,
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
  const _OrderTabs({required this.selected, required this.onSelected});

  final OrderFilter selected;
  final ValueChanged<OrderFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final int selectedIndex = OrderFilter.values.indexOf(selected);
    final List<String> labels = [
      for (final OrderFilter filter in OrderFilter.values)
        AppStrings.trOf(context, filter.label),
    ];

    const double baseFont = 12;
    final TextStyle measureStyle = DefaultTextStyle.of(context).style
        .copyWith(fontSize: baseFont, fontWeight: FontWeight.w600);
    final TextDirection direction = Directionality.of(context);
    final List<double> textWidths = <double>[];
    for (final String label in labels) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: label, style: measureStyle),
        maxLines: 1,
        textDirection: direction,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      // Buffer prevents sub-pixel/layout rounding overflow on some devices.
      textWidths.add(painter.width.ceilToDouble() + 3);
    }

    const double visibleWidth = 368;
    const double innerPad = 4; // 2px left + 2px right inside track
    const double borderWidth = 2; // 1px border on each side
    const double safety = 6;
    const double available = visibleWidth - innerPad - borderWidth - safety;
    const double minSidePad = 6;
    const double maxSidePad = 22;
    final int count = labels.length;
    final double textTotal = textWidths.fold<double>(0, (sum, w) => sum + w);
    final double sidePad = count == 0
        ? maxSidePad
        : ((available - textTotal) / (2 * count)).clamp(minSidePad, maxSidePad);
    final List<double> tabWidths = <double>[
      for (final double w in textWidths) w + (sidePad * 2),
    ];

    final double trackWidth = math.max(
      visibleWidth,
      tabWidths.fold<double>(innerPad, (sum, w) => sum + w) +
          borderWidth +
          safety,
    );
    double selectedLeft = 2;
    for (int i = 0; i < selectedIndex; i++) {
      selectedLeft += tabWidths[i];
    }
    final double selectedWidth = tabWidths[selectedIndex];

    return SizedBox(
      width: 368,
      height: 44,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Container(
          width: trackWidth,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.filterBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.tabTrackBorder),
          ),
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                left: selectedLeft,
                top: 2,
                bottom: 2,
                width: selectedWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.darkCard,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x14000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(
                  children: [
                    for (int i = 0; i < OrderFilter.values.length; i++)
                      SizedBox(
                        width: tabWidths[i],
                        child: GestureDetector(
                          key: ValueKey(
                            'order-filter-${OrderFilter.values[i].name}',
                          ),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelected(OrderFilter.values[i]),
                          child: HoverPress.chip(
                            child: Center(
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: sidePad,
                                ),
                                child: Text(
                                  labels[i],
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.visible,
                                  style: TextStyle(
                                    fontSize: baseFont,
                                    fontWeight: FontWeight.w600,
                                    color: selected == OrderFilter.values[i]
                                        ? Colors.white
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterSheet extends StatelessWidget {
  const _FilterSheet({required this.selected});

  final OrderFilter selected;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppStrings.trOf(context, 'Filter orders'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final OrderFilter filter in OrderFilter.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(AppStrings.trOf(context, filter.label)),
                trailing: selected == filter
                    ? const Icon(Icons.check_rounded, color: AppColors.primary)
                    : null,
                onTap: () => Navigator.of(context).pop(filter),
              ),
          ],
        ),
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
                borderRadius: BorderRadius.all(Radius.circular(2)),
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
                key: ValueKey('order-sort-${option.name}'),
                borderRadius: const BorderRadius.all(Radius.circular(14)),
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
                          AppStrings.trOf(context, option.label),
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
    required this.height,
    required this.store,
    required this.orderId,
    required this.date,
    required this.itemCount,
    required this.iconBg,
    this.iconColor = const Color(0xFF5A4A1A),
    required this.thumbImages,
    required this.extra,
    required this.price,
    required this.status,
    required this.onTap,
  });

  final double height;
  final String store;
  final String orderId;
  final String date;
  final int itemCount;
  final Color iconBg;
  final Color iconColor;
  final List<String> thumbImages;
  final String extra;
  final String price;
  final OrderStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        key: ValueKey<String>('order-card-$orderId'),
        width: 368,
        height: height,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.all(Radius.circular(24)),
          border: Border.all(color: const Color(0x14000000)),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x08000000),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned(
              left: 14,
              top: 12,
              width: 48,
              height: 48,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: iconBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.storefront_rounded,
                  size: 26,
                  color: iconColor,
                ),
              ),
            ),
            Positioned(
              left: 70,
              top: 14,
              width: 184,
              child: Text(
                store,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Positioned(
              left: 70,
              top: 35,
              right: 102,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    orderId,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.15,
                      fontWeight: FontWeight.w500,
                      color: AppColors.tabGray,
                    ),
                  ),
                  if (date.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          date,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.15,
                            fontWeight: FontWeight.w500,
                            color: AppColors.tabGray,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              left: 70,
              top: date.isNotEmpty ? 68 : 57,
              width: 184,
              child: Text(
                '$itemCount ${itemCount == 1 ? 'item' : AppStrings.trOf(context, 'items')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: FontWeight.w500,
                  color: AppColors.tabGray,
                ),
              ),
            ),
            Positioned(
              left: 269,
              top: 15,
              width: 1,
              height: height - 30,
              child: const ColoredBox(color: Color(0x1A000000)),
            ),
            Positioned(
              right: 16,
              top: 11,
              child: _OrderStatusPill(status: status),
            ),
            if (thumbImages.isNotEmpty)
              for (int i = 0; i < thumbImages.length; i++)
                Positioned(
                  left: 20.0 + i * 54.0,
                  bottom: 12,
                  child: Container(
                    width: 46,
                    height: 46,
                    clipBehavior: Clip.antiAlias,
                    decoration: const BoxDecoration(
                      color: AppColors.iconCircle,
                      borderRadius: BorderRadius.all(Radius.circular(10)),
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: const BorderRadius.all(Radius.circular(10)),
                      border: Border.fromBorderSide(
                        BorderSide(color: AppColors.cardBorder),
                      ),
                    ),
                    child: OrderItemImage(
                      key: ValueKey<String>('order-thumb-$i'),
                      imageUrl: thumbImages[i],
                      width: 46,
                      height: 46,
                      fallback: const Icon(
                        Icons.eco_outlined,
                        size: 20,
                        color: AppColors.darkCard,
                      ),
                    ),
                  ),
                ),
            if (extra.isNotEmpty)
              Positioned(
                left: 20.0 + thumbImages.length * 54.0,
                bottom: 12,
                child: Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.filterBg,
                    borderRadius: BorderRadius.all(Radius.circular(10)),
                  ),
                  child: Text(
                    extra,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.darkCard,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 282,
              right: 34,
              top: (height / 2) - 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      price,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 18,
                        height: 1,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      AppStrings.trOf(context, 'Total Order'),
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 10,
                        height: 1.1,
                        color: AppColors.tabGray,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 7,
              top: 0,
              bottom: 0,
              child: Center(
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 25,
                  color: AppColors.tabGray,
                ),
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
  const _OrderStatusPill({required this.status});

  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color dot;

    switch (status) {
      case OrderStatus.accepted:
        bg = AppColors.filterBg;
        dot = AppColors.primary;

      case OrderStatus.pending:
        bg = AppColors.outOfStockBg;
        dot = AppColors.attentionRed;

      case OrderStatus.confirmed:
        bg = const Color(0xFFE1EFFA);
        dot = const Color(0xFF1A73E8);

      case OrderStatus.delivered:
        bg = const Color(0xFFDDF3E4);
        dot = const Color(0xFF1D6B38);

      case OrderStatus.rejected:
        bg = AppColors.attentionRedBg;
        dot = AppColors.attentionRed;

      case OrderStatus.cancelled:
        bg = const Color(0xFFEFEFEF);
        dot = AppColors.tabGray;
    }

    return Container(
      constraints: const BoxConstraints(minWidth: 70, maxWidth: 96),
      height: 25,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        border: Border.all(color: const Color(0x12000000)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (status == OrderStatus.delivered)
            const Icon(Icons.check_rounded, size: 12, color: Color(0xFF1D6B38))
          else
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
          const SizedBox(width: 4),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                AppStrings.trOf(context, status.displayLabel),
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
