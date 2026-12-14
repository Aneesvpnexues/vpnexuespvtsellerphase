

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/order_store.dart';
import '../data/product_store.dart';
import '../data/seller_product_repository.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/design_canvas.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';
import '../widgets/product_image_view.dart';

/// My Products list (redesigned visuals).
///
/// Layout grid, keys, data flow, navigation, product image placement and the
/// pinned bottom nav are unchanged. Only card/tab/search/promo styling differs.
class MyProductsScreen extends StatefulWidget {
  const MyProductsScreen({super.key});

  static const double designWidth = 412;
  static const double designHeight = 1008;
  static const double trimTop = 44;

  @override
  State<MyProductsScreen> createState() => _MyProductsScreenState();
}

// Shared design tokens for this screen.
const Color _ink = Color(0xFF0D3B20);
const Color _limeSoft = Color(0xFFF3F9E4);
const Color _cardBorder = Color(0x0F000000);
const List<BoxShadow> _softShadow = [
  BoxShadow(color: Color(0x140D3B20), blurRadius: 16, offset: Offset(0, 6)),
];

class _MyProductsScreenState extends State<MyProductsScreen> {
  _ProductFilter _filter = _ProductFilter.all;
  String _query = '';
  double _slideDirection = 1.0;

  void _setFilter(_ProductFilter next) {
    if (next == _filter) return;
    setState(() {
      _slideDirection = next.index > _filter.index ? 1.0 : -1.0;
      _filter = next;
    });
  }

  @override
  void initState() {
    super.initState();
    _refreshFromSupabase();
  }

  /// Fetches the seller's listings from Supabase whenever the screen opens,
  /// so a fresh install or a login on another device shows the products
  /// immediately instead of waiting for the OTP/cold-start fetch. Failures
  /// keep whatever is already cached on this device.
  Future<void> _refreshFromSupabase() async {
    try {
      await SellerProductRepository().refresh(ProductStore.instance);
    } catch (_) {
      // Offline or backend unreachable — the list already holds whatever
      // hydrateFromStorage restored.
    }
  }

  int _totalSoldForProduct(Product product) {
    final String id = product.id.trim();
    final String name = product.name.trim().toLowerCase();
    int units = 0;
    for (final Order order in OrderStore.instance.orders) {
      if (order.status != OrderStatus.delivered) continue;
      for (final OrderItem item in order.items) {
        final bool sameId = id.isNotEmpty && item.productId.toString() == id;
        final bool sameName =
            name.isNotEmpty && item.productName.trim().toLowerCase() == name;
        if (sameId || sameName) units += item.quantity;
      }
    }
    return units;
  }

  List<Product> _visibleProducts(List<Product> products) {
    final query = _query.trim().toLowerCase();
    return [
      for (final product in products)
        if (_filter.matches(product) &&
            (query.isEmpty ||
                product.name.toLowerCase().contains(query) ||
                product.category.toLowerCase().contains(query)))
          product,
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ProductStore.instance,
      builder: (context, _) {
        final allProducts = ProductStore.instance.products;
        final products = _visibleProducts(allProducts);
        final double promoTop = products.isEmpty
            ? 430
            : 247 + products.length * 129 + 24;
        final double contentHeight = math.max(
          MyProductsScreen.designHeight,
          promoTop + 126 + 88 + 29,
        );
        return Scaffold(
          backgroundColor: AppColors.homeBg,
          body: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                Positioned.fill(
                  child: DesignCanvas(
                    designWidth: MyProductsScreen.designWidth,
                    designHeight: contentHeight,
                    trimTop: MyProductsScreen.trimTop,
                    child: Stack(
                      children: [
                        Positioned(
                          left: 0,
                          top: 68,
                          child: PageHeader(
                            title: AppStrings.trOf(context, 'My Products'),
                            onBack: () => goToHome(context),
                          ),
                        ),
                        Positioned(
                          left: 22,
                          top: 120,
                          child: _SearchBar(
                            productCount: products.length,
                            onQueryChanged: (value) =>
                                setState(() => _query = value),
                          ),
                        ),
                        Positioned(
                          left: 22,
                          top: 184,
                          child: _FilterTabs(
                            selected: _filter,
                            onSelected: _setFilter,
                          ),
                        ),
                        Positioned(
                          left: 0,
                          top: 247,
                          right: 0,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 360),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: const Threshold(0.0),
                            layoutBuilder: (currentChild, previousChildren) {
                              return currentChild ?? const SizedBox.shrink();
                            },
                            transitionBuilder: (child, animation) {
                              final bool isIncoming =
                                  child.key == ValueKey<_ProductFilter>(_filter);
                              const double slideDistance = 0.18;
                              final Offset begin = isIncoming
                                  ? Offset(_slideDirection * slideDistance, 0)
                                  : Offset(-_slideDirection * slideDistance, 0);
                              return ClipRect(
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: begin,
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              );
                            },
                            child: KeyedSubtree(
                              key: ValueKey<_ProductFilter>(_filter),
                              child: RepaintBoundary(
                                child: SizedBox(
                                  width: MyProductsScreen.designWidth,
                                  height: products.isEmpty
                                      ? (promoTop - 247)
                                      : products.length * 129.0,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      if (products.isEmpty)
                                        Positioned(
                                          left: 22,
                                          top: 0,
                                          child: _EmptyProductsState(
                                            filtered: allProducts.isNotEmpty,
                                          ),
                                        )
                                      else
                                        for (var i = 0; i < products.length; i++)
                                          Positioned(
                                            left: 22,
                                            top: i * 129,
                                            child: _ProductRow(
                                              product: products[i],
                                              totalSold: _totalSoldForProduct(
                                                products[i],
                                              ),
                                            ),
                                          ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 22,
                          top: promoTop,
                          child: _PromoCard(
                            onAdd: () => goToAddProduct(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: PinnedBottomNav(
                    selectedIndex: 1,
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
      },
    );
  }
}

enum _ProductFilter {
  all('All'),
  active('Active'),
  outOfStock('Out of Stock'),
  draft('Draft');

  const _ProductFilter(this.label);

  final String label;

  bool matches(Product product) => switch (this) {
    _ProductFilter.all => true,
    _ProductFilter.active => product.status == ProductStatus.active,
    _ProductFilter.outOfStock => product.status == ProductStatus.outOfStock,
    _ProductFilter.draft => product.status == ProductStatus.draft,
  };
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.productCount, required this.onQueryChanged});

  final int productCount;
  final ValueChanged<String> onQueryChanged;

  @override
  Widget build(BuildContext context) {
    final String countLabel = productCount == 1
        ? AppStrings.trOf(context, '1 Product')
        : AppStrings.trOf(
            context,
            '{count} Products',
          ).replaceAll('{count}', '$productCount');
    return Container(
      width: 368,
      height: 45,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(28)),
        border: Border.all(color: _cardBorder),
        boxShadow: _softShadow,
      ),
      child: Stack(
        children: [
          const Positioned(
            left: 16,
            top: 0,
            bottom: 0,
            child: Icon(Icons.search_rounded, size: 18, color: _ink),
          ),
          Positioned(
            left: 42,
            right: 110,
            top: 0,
            bottom: 0,
            child: Center(
              child: TextField(
                key: const ValueKey('products-search'),
                onChanged: onQueryChanged,
                textInputAction: TextInputAction.search,
                style: const TextStyle(fontSize: 12),
                cursorColor: AppColors.inputCaret,
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: AppStrings.trOf(context, 'Search vegetables...'),
                  hintStyle: TextStyle(fontSize: 12, color: Color(0x8A000000)),
                ),
              ),
            ),
          ),
          Positioned(
            right: 6,
            top: 7,
            child: Container(
              width: 99,
              height: 31,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: _ink,
                borderRadius: BorderRadius.all(Radius.circular(16)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  countLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.limeCard,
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

class _FilterTabs extends StatelessWidget {
  const _FilterTabs({required this.selected, required this.onSelected});

  final _ProductFilter selected;
  final ValueChanged<_ProductFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final bool isTa = Localizations.localeOf(context).languageCode == 'ta';
    TextStyle styleFor(_ProductFilter filter) => TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: selected == filter ? AppColors.limeCard : AppColors.tabGray,
    );

    if (isTa) {
      Widget tab(_ProductFilter filter, String key) {
        final bool active = selected == filter;
        return Expanded(
          child: GestureDetector(
            key: ValueKey(key),
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelected(filter),
            child: HoverPress.chip(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: active ? _ink : Colors.transparent,
                    borderRadius: const BorderRadius.all(Radius.circular(23)),
                  ),
                  child: Center(
                    child: Text(
                      AppStrings.trOf(context, filter.label),
                      style: styleFor(filter),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return Container(
        width: 368,
        height: 52,
        decoration: const BoxDecoration(
          color: Color(0xB8E3F1CC),
          borderRadius: BorderRadius.all(Radius.circular(28)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tab(_ProductFilter.all, 'products-filter-all'),
            tab(_ProductFilter.active, 'products-filter-active'),
            tab(_ProductFilter.outOfStock, 'products-filter-out-of-stock'),
            tab(_ProductFilter.draft, 'products-filter-draft'),
          ],
        ),
      );
    }

    final double pillLeft = switch (selected) {
      _ProductFilter.all => 4,
      _ProductFilter.active => 112,
      _ProductFilter.outOfStock => 194,
      _ProductFilter.draft => 298,
    };
    final double pillWidth = switch (selected) {
      _ProductFilter.all => 99,
      _ProductFilter.active => 60,
      _ProductFilter.outOfStock => 95,
      _ProductFilter.draft => 58,
    };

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
            width: pillWidth,
            height: 37,
            child: Container(
              decoration: const BoxDecoration(
                color: _ink,
                borderRadius: BorderRadius.all(Radius.circular(23)),
                boxShadow: _softShadow,
              ),
            ),
          ),
          Positioned(
            left: 4,
            top: 0,
            width: 99,
            height: 45,
            child: GestureDetector(
              key: const ValueKey('products-filter-all'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(_ProductFilter.all),
              child: HoverPress.chip(
                child: Center(
                  child: Text(
                    AppStrings.trOf(context, _ProductFilter.all.label),
                    style: styleFor(_ProductFilter.all),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 103,
            top: 0,
            width: 85,
            height: 45,
            child: GestureDetector(
              key: const ValueKey('products-filter-active'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(_ProductFilter.active),
              child: HoverPress.chip(
                child: Center(
                  child: Text(
                    AppStrings.trOf(context, _ProductFilter.active.label),
                    style: styleFor(_ProductFilter.active),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 188,
            top: 0,
            width: 106,
            height: 45,
            child: GestureDetector(
              key: const ValueKey('products-filter-out-of-stock'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(_ProductFilter.outOfStock),
              child: HoverPress.chip(
                child: Center(
                  child: Text(
                    AppStrings.trOf(context, _ProductFilter.outOfStock.label),
                    style: styleFor(_ProductFilter.outOfStock),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 294,
            top: 0,
            width: 70,
            height: 45,
            child: GestureDetector(
              key: const ValueKey('products-filter-draft'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(_ProductFilter.draft),
              child: HoverPress.chip(
                child: Center(
                  child: Text(
                    AppStrings.trOf(context, _ProductFilter.draft.label),
                    style: styleFor(_ProductFilter.draft),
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

class _EmptyProductsState extends StatelessWidget {
  const _EmptyProductsState({this.filtered = false});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('products-empty'),
      width: 368,
      height: 126,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(color: _cardBorder),
        boxShadow: _softShadow,
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: _limeSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.eco_outlined,
              size: 28,
              color: AppColors.iconDark,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    filtered
                        ? AppStrings.trOf(context, 'No matching products')
                        : AppStrings.trOf(context, 'No products yet'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.darkGreenInk,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    filtered
                        ? AppStrings.trOf(
                            context,
                            'Try another filter or search',
                          )
                        : AppStrings.trOf(
                            context,
                            'Your listings will appear here',
                          ),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.tabGray,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            key: const ValueKey('products-empty-add'),
            onTap: () => goToAddProduct(context),
            child: HoverPress.button(
              child: Container(
                width: 92,
                height: 32,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: const BoxDecoration(
                  color: AppColors.darkCard,
                  borderRadius: BorderRadius.all(Radius.circular(16)),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    AppStrings.trOf(context, 'Add product'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.limeLight,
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

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.product, required this.totalSold});

  final Product product;
  final int totalSold;

  /// Quick actions for the listing. Tapping the row opens the details page,
  /// so the ⋮ button is what offers Edit — kept as a bottom sheet so more
  /// actions can be added later without changing the row layout.
  Future<void> _publishProduct(BuildContext context) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String successMessage = AppStrings.trOf(context, 'Product published');
    final String errorMessage = AppStrings.trOf(
      context,
      'Could not publish product. Please try again.',
    );
    try {
      final Product updated = product.copyWith(status: ProductStatus.active);
      await SellerProductRepository().updateProduct(updated);
      messenger.showSnackBar(SnackBar(content: Text(successMessage)));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage)));
    }
  }

  void _showRowMenu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.cardWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(product.name, style: AppTextStyles.sectionHeader),
              const SizedBox(height: 4),
              Text(
                product.quantityLabel,
                style: const TextStyle(fontSize: 12, color: Color(0x7A000000)),
              ),
              const SizedBox(height: 8),
              if (product.status == ProductStatus.draft)
                ListTile(
                  key: ValueKey('my-product-publish-${product.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.publish_outlined,
                    size: 20,
                    color: AppColors.darkGreenInk,
                  ),
                  title: Text(AppStrings.trOf(context, 'Publish')),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _publishProduct(context);
                  },
                ),
              ListTile(
                key: const ValueKey('my-product-edit'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: AppColors.darkGreenInk,
                ),
                title: Text(AppStrings.trOf(context, 'Edit product')),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  goToEditProduct(context, product);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = _statusAccent(product.status);
    return GestureDetector(
      key: ValueKey('my-product-${product.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => goToProductDetails(context, product: product),
      child: Container(
        width: 368,
        height: 116,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.all(Radius.circular(24)),
          border: Border.all(color: _cardBorder),
          boxShadow: _softShadow,
        ),
        child: Stack(
          children: [
            // Product image — same position and size as before.
            Positioned(left: 7, top: 7, child: _ProductImage(product: product)),
            Positioned(
              left: 82,
              top: 13,
              child: GestureDetector(
                key: ValueKey('my-product-menu-${product.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _showRowMenu(context),
                child: HoverPress.icon(child: const _DotsIcon()),
              ),
            ),
            Positioned(
              left: 122,
              top: 8,
              right: 106,
              bottom: 8,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    style: AppTextStyles.productName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    product.quantityLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0x7A000000),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _StatusPill(status: product.status),
                  const Spacer(),
                  Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: const BoxDecoration(
                          color: _limeSoft,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.trending_up_rounded,
                          size: 14,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              AppStrings.trOf(context, 'Total sold'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                color: Color(0x7A000000),
                                height: 1.0,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$totalSold ${AppStrings.trOf(context, 'sold')}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                height: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // Price panel.
            Positioned(
              right: 7,
              top: 7,
              bottom: 7,
              width: 87,
              child: Container(
                decoration: const BoxDecoration(
                  color: _limeSoft,
                  borderRadius: BorderRadius.all(Radius.circular(18)),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                product.priceLabel,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: _ink,
                                  height: 1.0,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '/ ${product.unit}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0x87000000),
                                  height: 1.0,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Status accent or Publish button if draft.
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 8,
                      child: product.status == ProductStatus.draft
                          ? GestureDetector(
                              key: ValueKey('my-product-publish-btn-${product.id}'),
                              onTap: () => _publishProduct(context),
                              child: HoverPress.button(
                                child: Container(
                                  height: 24,
                                  decoration: const BoxDecoration(
                                    color: _ink,
                                    borderRadius: BorderRadius.all(Radius.circular(12)),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    AppStrings.trOf(context, 'Publish'),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.limeCard,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : Center(
                              child: Container(
                                width: 28,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: accent,
                                  borderRadius: const BorderRadius.all(
                                    Radius.circular(2),
                                  ),
                                ),
                              ),
                            ),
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

class _ProductImage extends StatelessWidget {
  const _ProductImage({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 98,
      height: 102,
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        child: ProductImageView(product: product),
      ),
    );
  }
}

Color _statusAccent(ProductStatus status) {
  switch (status) {
    case ProductStatus.active:
      return AppColors.limeCard;
    case ProductStatus.outOfStock:
      return AppColors.attentionRed;
    case ProductStatus.draft:
      return AppColors.tabGray;
  }
}

class _DotsIcon extends StatelessWidget {
  const _DotsIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 18,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: const Icon(Icons.more_vert, size: 10, color: Colors.black),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final ProductStatus status;

  @override
  Widget build(BuildContext context) {
    final String label;
    final Color bg;
    final Color dot;
    switch (status) {
      case ProductStatus.active:
        label = 'Active';
        bg = AppColors.filterBg;
        dot = AppColors.primary;
      case ProductStatus.outOfStock:
        label = 'Out of Stock';
        bg = AppColors.outOfStockBg;
        dot = AppColors.attentionRed;
      case ProductStatus.draft:
        label = 'Draft';
        bg = Colors.white;
        dot = AppColors.tabGray;
    }
    final double width = status == ProductStatus.outOfStock ? 89 : 61;
    return Container(
      width: width,
      height: 19,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.all(Radius.circular(11)),
        border: Border.all(color: const Color(0x12000000)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
            Text(
              AppStrings.trOf(context, label),
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Promo card: night scene. Two oil lamps with swaying flames push the darkness
// back, light the text and button, and cast soft shadows. A crescent moon and
// twinkling stars sit in the sky. One 2.4 s controller drives everything and
// loops seamlessly.
// ---------------------------------------------------------------------------

const double _tau = 2 * math.pi;

// (centre x, bowl rim y, scale, phase) in card coordinates (368 x 126).
const List<(double, double, double, double)> _lampSpecs = [
  (250, 98, 1.0, 0.0),
  (314, 107, 0.8, 1.9),
];

double _lampWind(double t, double phase) =>
    0.65 * math.sin(_tau * t + phase) +
    0.35 * math.sin(_tau * 3 * t + phase * 1.7);

double _lampFlicker(double t, double phase) =>
    0.5 * math.sin(_tau * 5 * t + phase) +
    0.3 * math.sin(_tau * 8 * t + phase * 2.3) +
    0.2 * math.sin(_tau * 13 * t + phase);

/// Colours for the promo scene, one set per brightness.
/// Dark = deep night. Light = softer dusk. Both keep the moon, water and lamps.
class _PromoPalette {
  const _PromoPalette({
    required this.sky,
    required this.waterTop,
    required this.waterBottom,
    required this.hill,
    required this.border,
    required this.shadow,
    required this.vignette,
    required this.glowBoost,
    required this.stars,
  });

  final List<Color> sky;
  final Color waterTop;
  final Color waterBottom;
  final Color hill;
  final Color border;
  final List<BoxShadow> shadow;
  final double vignette; // edge darkness 0..1
  final double glowBoost; // strength of lamp/moon light
  final double stars; // star visibility 0..1

  static const night = _PromoPalette(
    sky: [Color(0xFF07241A), Color(0xFF0B2A33)],
    waterTop: Color(0xFF0D3A3A),
    waterBottom: Color(0xFF041A19),
    hill: Color(0xFF04150F),
    border: Color(0x1FCAEA71),
    shadow: [
      BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 6)),
    ],
    vignette: 0.55,
    glowBoost: 1.0,
    stars: 1.0,
  );

  static const dusk = _PromoPalette(
    sky: [Color(0xFF2C5F57), Color(0xFF3F7A73)],
    waterTop: Color(0xFF2A6A66),
    waterBottom: Color(0xFF12403D),
    hill: Color(0xFF173F37),
    border: Color(0x1A0D3B20),
    shadow: [
      BoxShadow(color: Color(0x1A0D3B20), blurRadius: 16, offset: Offset(0, 6)),
    ],
    vignette: 0.35,
    glowBoost: 0.75,
    stars: 0.55,
  );
}

class _PromoCard extends StatelessWidget {
  const _PromoCard({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final _PromoPalette p = isDark ? _PromoPalette.night : _PromoPalette.dusk;
    return Container(
      key: const ValueKey('products-promo'),
      width: 368,
      height: 126,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: p.sky,
        ),
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(color: p.border),
        boxShadow: p.shadow,
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // Moon, water, lamps and all light, painted and animated.
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(child: _PromoScene(palette: p)),
              ),
            ),
            Positioned(
              left: 19,
              top: 15,
              child: Text(
                AppStrings.trOf(context, 'List more fresh\nproducts'),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  height: 16 / 15,
                  letterSpacing: 0.2,
                  color: Colors.white,
                  shadows: [
                    Shadow(color: Color(0x99000000), blurRadius: 6, offset: Offset(0, 1)),
                    Shadow(color: Color(0x40FFB347), blurRadius: 14),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 19,
              top: 54,
              child: Text(
                AppStrings.trOf(
                  context,
                  'Reach more customers and \ngrow your farm business.',
                ),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  height: 13 / 10,
                  letterSpacing: 0.1,
                  color: Color(0xE6FFFFFF),
                  shadows: [
                    Shadow(color: Color(0x99000000), blurRadius: 4, offset: Offset(0, 1)),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 19,
              top: 91,
              child: GestureDetector(
                key: const ValueKey('products-add-product'),
                onTap: onAdd,
                behavior: HitTestBehavior.opaque,
                child: HoverPress.button(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0xFFCAEA71),
                      borderRadius: BorderRadius.all(Radius.circular(14)),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x55CAEA71),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 15,
                          height: 15,
                          decoration: const BoxDecoration(
                            color: Color(0xFF0D3B20),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.add,
                            size: 9,
                            color: Color(0xFFCAEA71),
                          ),
                        ),
                        const SizedBox(width: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            AppStrings.trOf(context, 'Add product'),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0D3B20),
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Night scene: full moon, drifting water, two oil lamps floating on it.
/// Flames sway in the wind, the lamps bob and send ripples, and their light
/// (plus the moon's) shows on the water and lifts the darkness of the card.
/// Loops seamlessly every 7.2 s.
class _PromoScene extends StatefulWidget {
  const _PromoScene({required this.palette});

  final _PromoPalette palette;

  @override
  State<_PromoScene> createState() => _PromoSceneState();
}

class _PromoSceneState extends State<_PromoScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 7200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Respect the system "reduce motion" setting: show a still frame.
    if (MediaQuery.of(context).disableAnimations) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: CustomPaint(
        painter: _ScenePainter(anim: _controller, p: widget.palette),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter({required this.anim, required this.p}) : super(repaint: anim);

  final Animation<double> anim;
  final _PromoPalette p;

  static const double _tau = 2 * math.pi;
  static const double _waterTop = 74;
  static const Offset _moon = Offset(331, 31);
  static const double _moonR = 15;

  // (centre x, rim y, scale, phase) in card coordinates (368 x 126).
  static const List<(double, double, double, double)> _lamps = [
    (250, 91, 1.0, 0.0),
    (310, 100, 0.8, 1.9),
  ];

  static const List<Offset> _stars = [
    Offset(190, 14), Offset(215, 30), Offset(240, 12), Offset(272, 22),
    Offset(298, 10), Offset(356, 12), Offset(205, 52), Offset(350, 54),
    Offset(170, 34),
  ];

  double _wind(double t, double ph) =>
      0.65 * math.sin(_tau * 3 * t + ph) + 0.35 * math.sin(_tau * 9 * t + ph * 1.7);

  double _flicker(double t, double ph) =>
      0.5 * math.sin(_tau * 15 * t + ph) +
      0.3 * math.sin(_tau * 24 * t + ph * 2.3) +
      0.2 * math.sin(_tau * 39 * t + ph);

  Path _flamePath(double bx, double by, double w, double h, double dx) {
    final double tx = bx + dx;
    final double ty = by - h;
    return Path()
      ..moveTo(bx, by)
      ..cubicTo(bx - w, by - h * 0.25, bx - w * 0.6 + dx * 0.4, by - h * 0.7, tx, ty)
      ..cubicTo(bx + w * 0.6 + dx * 0.4, by - h * 0.7, bx + w, by - h * 0.25, bx, by)
      ..close();
  }

  Color _rgba(int r, int g, int b, double a) =>
      Color.fromRGBO(r, g, b, a.clamp(0.0, 1.0).toDouble());

  @override
  void paint(Canvas canvas, Size size) {
    final double t = anim.value;
    final Rect full = Offset.zero & size;
    final double boost = p.glowBoost;

    // Per-lamp animation state.
    final List<double> flick = [for (final l in _lamps) _flicker(t, l.$4)];
    final List<double> bob = [
      for (final l in _lamps) 1.1 * l.$3 * math.sin(_tau * 3 * t + l.$4 * 1.3),
    ];
    final double avgFlick = flick.reduce((a, b) => a + b) / flick.length;
    final double intensity = 0.88 + 0.12 * avgFlick;

    // ---- Sky: stars -------------------------------------------------------
    for (var i = 0; i < _stars.length; i++) {
      final double tw = 0.5 + 0.5 * math.sin(_tau * (3 + (i % 3) * 3) * t + i * 1.3);
      canvas.drawCircle(
        _stars[i],
        0.7 + 0.4 * (i % 2),
        Paint()..color = _rgba(255, 255, 255, (0.25 + 0.55 * tw) * p.stars),
      );
    }

    // ---- Full moon (white mixed with yellow) -------------------------------
    canvas.drawCircle(
      _moon,
      48,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [_rgba(255, 244, 200, 0.38 * boost), _rgba(255, 244, 200, 0)],
        ).createShader(Rect.fromCircle(center: _moon, radius: 48)),
    );
    canvas.drawCircle(
      _moon,
      _moonR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.3),
          colors: [Color(0xFFFFFFF6), Color(0xFFFFF1BC), Color(0xFFFFDC85)],
          stops: [0.0, 0.6, 1.0],
        ).createShader(Rect.fromCircle(center: _moon, radius: _moonR)),
    );
    final Paint crater = Paint()..color = const Color(0x22B89A3C);
    canvas.drawCircle(_moon + const Offset(-4, -3), 2.6, crater);
    canvas.drawCircle(_moon + const Offset(4.5, 3), 3.2, crater);
    canvas.drawCircle(_moon + const Offset(-1, 6.5), 1.8, crater);

    // ---- Distant hills (silhouette shadow on the horizon) -------------------
    canvas.drawPath(
      Path()
        ..moveTo(120, _waterTop)
        ..quadraticBezierTo(170, 58, 215, 68)
        ..quadraticBezierTo(250, 74, 275, 66)
        ..quadraticBezierTo(320, 54, 368, 64)
        ..lineTo(368, _waterTop)
        ..close(),
      Paint()..color = p.hill,
    );

    // ---- Water body ---------------------------------------------------------
    final Rect water = Rect.fromLTRB(0, _waterTop, size.width, size.height);
    canvas.drawRect(
      water,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.waterTop, p.waterBottom],
        ).createShader(water),
    );

    // Moving wave lines (alternating direction and speed).
    for (var j = 0; j < 6; j++) {
      final double y0 = _waterTop + 6 + j * 9.0;
      final double amp = 0.7 + j * 0.25;
      final double wl = 24.0 + j * 7;
      final int dir = j.isEven ? 1 : -1;
      final int speed = 1 + (j % 2);
      final double ph = j * 1.3;
      final Path wave = Path();
      for (double x = 90; x <= size.width + 6; x += 6) {
        final double y =
            y0 + amp * math.sin(_tau * x / wl - dir * _tau * speed * t + ph);
        if (x == 90) {
          wave.moveTo(x, y);
        } else {
          wave.lineTo(x, y);
        }
      }
      canvas.drawPath(
        wave,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = _rgba(200, 255, 240, 0.07 + 0.015 * j),
      );
    }

    // Soft fade so the text side stays readable.
    final Color mid = Color.lerp(p.sky[0], p.sky[1], 0.5)!;
    final Rect fade = Rect.fromLTRB(0, _waterTop - 16, 190, size.height);
    canvas.drawRect(
      fade,
      Paint()
        ..shader = LinearGradient(
          colors: [_rgba(mid.red, mid.green, mid.blue, 0.95), _rgba(mid.red, mid.green, mid.blue, 0)],
        ).createShader(fade),
    );

    // ---- Moon reflection on the water --------------------------------------
    for (var i = 0; i < 10; i++) {
      final double y = _waterTop + 4 + i * 4.6;
      final double x = _moon.dx + math.sin(_tau * 3 * t - i * 0.9) * (2 + i * 0.6);
      final double w = math.max(4.0, 16 - i * 0.9 + 3 * math.sin(_tau * 6 * t + i * 1.7));
      final double a = 0.34 * (1 - i / 10) * (0.6 + 0.4 * math.sin(_tau * 6 * t + i * 2.1));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, y), width: w, height: 1.8),
          const Radius.circular(1),
        ),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = _rgba(255, 244, 200, a * boost),
      );
    }

    // ---- Lamps on the water: shadow, ripples, light reflection -------------
    for (var i = 0; i < _lamps.length; i++) {
      final (double cx, double cy, double s, double ph) = _lamps[i];
      final double wl = cy + 5 * s + bob[i];
      final double lampInt = 0.88 + 0.12 * flick[i];

      // Contact shadow under the bowl.
      canvas.drawOval(
        Rect.fromCenter(center: Offset(cx, wl + 1), width: 36 * s, height: 6 * s),
        Paint()..color = const Color(0x59000000),
      );

      // Ripples spreading from the lamp.
      for (var r = 0; r < 3; r++) {
        final double prog = (t * 3 + r / 3 + ph / 10) % 1.0;
        final double rw = (20 + prog * 46) * s;
        canvas.drawOval(
          Rect.fromCenter(center: Offset(cx, wl + 0.5), width: rw, height: rw * 0.22),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = _rgba(255, 210, 150, 0.35 * (1 - prog) * boost),
        );
      }

      // Warm pool of light on the water.
      canvas.save();
      canvas.translate(cx, wl + 6);
      canvas.scale(2.4, 0.7);
      canvas.drawCircle(
        Offset.zero,
        26 * s,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [_rgba(255, 170, 70, 0.40 * lampInt * boost), _rgba(255, 150, 40, 0)],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: 26 * s)),
      );
      canvas.restore();

      // Shimmering, broken reflection column of the flame.
      for (var k = 0; k < 14; k++) {
        final double y = wl + 2 + k * 3.2;
        final double fall = 1 - k / 14;
        final double x = cx + math.sin(_tau * 3 * t - k * 0.8 + ph) * (1.2 + k * 0.35) * s;
        final double w =
            math.max(3.0, (15 - k * 0.55) * s + 2.5 * s * math.sin(_tau * 6 * t + k * 1.9 + ph));
        final double a =
            0.55 * fall * lampInt * (0.55 + 0.45 * math.sin(_tau * 6 * t + k * 2.3 + ph));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x, y), width: w, height: 1.9),
            const Radius.circular(1),
          ),
          Paint()
            ..blendMode = BlendMode.plus
            ..color = _rgba(255, 170, 70, a * boost),
        );
      }
    }

    // ---- Shadows: darkness toward the edges -------------------------------
    canvas.drawRect(
      full,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0x00000000),
            const Color(0x00000000),
            _rgba(0, 0, 0, p.vignette),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: const Offset(270, 70), radius: 240)),
    );

    // ---- Light from the lamps lifts the darkness --------------------------
    canvas.drawRect(
      full,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            _rgba(255, 170, 60, 0.30 * intensity * boost),
            _rgba(255, 140, 40, 0.10 * intensity * boost),
            _rgba(255, 140, 40, 0),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(Rect.fromCircle(center: const Offset(282, 82), radius: 200)),
    );

    // ---- Lamps: glow, bowl, flame ------------------------------------------
    for (var i = 0; i < _lamps.length; i++) {
      final (double cx, double cy, double s, double ph) = _lamps[i];
      final double sway = _wind(t, ph);
      final double fl = flick[i];
      final double h = 21 * s * (1 + 0.09 * fl);
      final double w = 7.5 * s * (1 - 0.05 * fl);
      final double dx = sway * 4.5 * s;
      final double ry = cy + bob[i]; // rim y after bobbing
      final double by = -3 * s; // flame base, relative to the rim

      // Local glow around the flame.
      final Offset glowC = Offset(cx + dx * 0.5, ry + by - h * 0.45);
      canvas.drawCircle(
        glowC,
        52 * s,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [_rgba(255, 190, 80, 0.55 * (0.9 + 0.1 * fl) * boost), _rgba(255, 150, 40, 0)],
          ).createShader(Rect.fromCircle(center: glowC, radius: 52 * s)),
      );

      canvas.save();
      canvas.translate(cx, ry);
      canvas.rotate(0.035 * math.sin(_tau * 3 * t + ph + 1.0));

      // Clay bowl (diya).
      final Path bowl = Path()
        ..moveTo(-15 * s, 0)
        ..quadraticBezierTo(-13 * s, 10 * s, 0, 10 * s)
        ..quadraticBezierTo(13 * s, 10 * s, 15 * s, 0)
        ..close();
      canvas.drawPath(
        bowl,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFD9763A), Color(0xFF8A3E17)],
          ).createShader(Rect.fromLTWH(-15 * s, 0, 30 * s, 10 * s)),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 30 * s, height: 6 * s),
        Paint()..color = const Color(0xFFE9955A),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 24 * s, height: 4 * s),
        Paint()..color = const Color(0xFFB8741F),
      );
      // Water line cutting across the lower bowl.
      canvas.drawLine(
        Offset(-12 * s, 5 * s),
        Offset(12 * s, 5 * s),
        Paint()
          ..color = _rgba(200, 255, 240, 0.18)
          ..strokeWidth = 1,
      );
      // Wick.
      canvas.drawLine(
        Offset.zero,
        Offset(dx * 0.1, by),
        Paint()
          ..color = const Color(0xFF3B2412)
          ..strokeWidth = 1.4 * s
          ..strokeCap = StrokeCap.round,
      );

      // Flame: soft outer, bright inner, blue base.
      canvas.drawPath(
        _flamePath(0, by, w, h, dx),
        Paint()
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.9 * s)
          ..shader = const LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Color(0xFFFFC107), Color(0xFFFF7A1A), Color(0xFFE64A19)],
          ).createShader(Rect.fromLTRB(-w, by - h, w, by)),
      );
      canvas.drawPath(
        _flamePath(0, by, w * 0.5, h * 0.6, dx * 0.55),
        Paint()
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.5 * s)
          ..shader = const LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Color(0xFFFFFBE0), Color(0xFFFFE082)],
          ).createShader(Rect.fromLTRB(-w, by - h, w, by)),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(0, by - 1.2 * s), width: 4.5 * s, height: 3.5 * s),
        Paint()..color = const Color(0x994FC3F7),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ScenePainter old) => old.p != p;
}