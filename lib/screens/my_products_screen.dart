import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/order_store.dart';
import '../data/product_store.dart';
import '../data/seller_order_repository.dart';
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

/// My Products list — replica of Zeplin
/// "Android Compact - 123" (project 6a8d49709e27bd8b35213d35,
/// screen 6ad1ae1c0e2a2f1a17cbef0e).
///
/// Built against a 412x1008 artboard. Same zoom-scroll pattern as 117:
/// fit width, scroll vertically. Listings come from the shared in-memory
/// [ProductStore]; the status tabs and search box filter the visible rows.
class MyProductsScreen extends StatefulWidget {
  const MyProductsScreen({super.key});

  static const double designWidth = 412;
  static const double designHeight = 1008;
  static const double trimTop = 44;

  @override
  State<MyProductsScreen> createState() => _MyProductsScreenState();
}

class _MyProductsScreenState extends State<MyProductsScreen> {
  _ProductFilter _filter = _ProductFilter.all;
  String _query = '';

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
      await Future.wait<void>([
        SellerProductRepository().refresh(ProductStore.instance),
        SellerOrderRepository.instance.refresh(OrderStore.instance),
      ]);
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
    final List<Product> visible = [
      for (final product in products)
        if (_filter.matches(product) &&
            (query.isEmpty ||
                product.name.toLowerCase().contains(query) ||
                product.category.toLowerCase().contains(query)))
          product,
    ];
    // Priority order: active, then out of stock, then draft.
    visible.sort((Product a, Product b) {
      final int pa = _statusPriority(a);
      final int pb = _statusPriority(b);
      if (pa != pb) return pa.compareTo(pb);
      return a.id.compareTo(b.id);
    });
    return visible;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([ProductStore.instance, OrderStore.instance]),
      builder: (context, _) {
        final allProducts = ProductStore.instance.products;
        final products = _visibleProducts(allProducts);
        final double promoTop = products.isEmpty
            ? 430
            : 247 + products.length * 129 + 2;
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
                            onSelected: (filter) =>
                                setState(() => _filter = filter),
                            counts: {
                              for (final filter in _ProductFilter.values)
                                filter: allProducts
                                    .where(filter.matches)
                                    .length,
                            },
                          ),
                        ),
                        if (products.isEmpty)
                          Positioned(
                            left: 22,
                            top: 247,
                            child: _EmptyProductsState(
                              filtered: allProducts.isNotEmpty,
                            ),
                          )
                        else
                          for (var i = 0; i < products.length; i++)
                            Positioned(
                              left: 22,
                              top: 247 + i * 129,
                              child: _ProductRow(
                                product: products[i],
                                totalSold: _totalSoldForProduct(products[i]),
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
        : AppStrings.trOf(context, '{count} Products').replaceAll('{count}', '$productCount');
    return Container(
      width: 368,
      height: 45,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      child: Stack(
        children: [
          const Positioned(
            left: 16,
            top: 0,
            bottom: 0,
            child: Icon(Icons.search, size: 14, color: Color(0x8A000000)),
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
                color: AppColors.limeCard,
                borderRadius: BorderRadius.all(Radius.circular(14)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  countLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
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
  const _FilterTabs({
    required this.selected,
    required this.onSelected,
    required this.counts,
  });

  final _ProductFilter selected;
  final ValueChanged<_ProductFilter> onSelected;
  final Map<_ProductFilter, int> counts;

  @override
  Widget build(BuildContext context) {
    TextStyle styleFor(_ProductFilter filter) => TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: selected == filter ? AppColors.textPrimary : AppColors.tabGray,
    );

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
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                  color: active ? Colors.white : Colors.transparent,
                  borderRadius: const BorderRadius.all(Radius.circular(23)),
                ),
                child: Center(
                  child: Text(
                    '${AppStrings.trOf(context, filter.label)} '
                    '(${counts[filter]})',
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
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: const Color(0x12000000)),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: AppColors.iconCircle,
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
  void _showRowMenu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.cardWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
              ListTile(
                key: const ValueKey('my-product-edit'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: AppColors.darkGreenInk,
                ),
                title: const Text('Edit product'),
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
    final bool showPublish = product.status == ProductStatus.draft;
    return GestureDetector(
      key: ValueKey('my-product-${product.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => goToProductDetails(context, product: product),
      child: SizedBox(
        width: 368,
        height: 116,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                width: 277,
                height: 116,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.all(Radius.circular(20)),
                  border: Border.all(color: const Color(0x12000000)),
                ),
              ),
            ),
            Positioned(
              left: 277,
              top: 0,
              child: Container(
                width: 87,
                height: 116,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.all(Radius.circular(20)),
                  border: Border.all(color: const Color(0x12000000)),
                ),
              ),
            ),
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
              top: 6,
              right: 96,
              bottom: 6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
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
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0x7A000000),
                      height: 1.0,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'ID: ${product.id}',
                    style: const TextStyle(
                      fontSize: 10,
                      color: Color(0x7A000000),
                      height: 1.0,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  _StatusPill(status: product.status),
                  const SizedBox(height: 4),
                  Text(
                    AppStrings.trOf(context, 'Total sold'),
                    style: TextStyle(
                      fontSize: 10,
                      color: Color(0x7A000000),
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$totalSold ${AppStrings.trOf(context, 'sold')}',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 276,
              top: 18,
              child: Container(
                width: 1,
                height: 80,
                color: AppColors.priceDivider,
              ),
            ),
            Positioned(
              left: 277,
              top: 41,
              width: 87,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      product.priceLabel,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        height: 1.0,
                      ),
                    ),
                    const SizedBox(height: 2),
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
            Positioned(
              right: 0,
              top: 19,
              child: Container(
                width: 4,
                height: 80,
                decoration: BoxDecoration(
                  color: _statusAccent(product.status),
                  borderRadius: const BorderRadius.all(Radius.circular(2)),
                ),
              ),
            ),
            if (showPublish)
              Positioned(
                left: 122,
                bottom: 4,
                child: Container(
                  width: 150,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.darkCard,
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                  child: Text(
                    AppStrings.trOf(context, 'Publish'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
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
        child: ProductImageView(
          product: product,
        ),
      ),
    );
  }
}

/// Status tag shown on each product row so the listing communicates the
/// product's state (active / out of stock / draft).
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

/// Priority used to sort the product listing: active first, then out of
/// stock, then draft.
int _statusPriority(Product product) {
  switch (product.status) {
    case ProductStatus.active:
      return 0;
    case ProductStatus.outOfStock:
      return 1;
    case ProductStatus.draft:
      return 2;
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
      ),
      child: const Icon(Icons.more_vert, size: 8, color: Colors.black),
    );
  }
}

class _PromoCard extends StatelessWidget {
  const _PromoCard({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('products-promo'),
      width: 368,
      height: 126,
      decoration: const BoxDecoration(
        color: AppColors.promoBg,
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          // Layered field waves from Zeplin Group 263 (Vector 34/35/36).
          const Positioned(
            left: 61,
            top: 64,
            child: _PromoWave(width: 302, height: 60, color: Color(0xFFE9F5C4)),
          ),
          const Positioned(
            left: 94,
            top: 79,
            child: _PromoWave(width: 270, height: 47, color: Color(0xFFDDF0B4)),
          ),
          const Positioned(
            left: 124,
            top: 98,
            child: _PromoWave(width: 240, height: 28, color: Color(0xFFD2E89B)),
          ),
          // Soil lines Vector 37/38.
          Positioned(
            left: 197,
            top: 107,
            child: Container(
              width: 107,
              height: 4,
              decoration: const BoxDecoration(
                color: Color(0xFF739B4A),
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
            ),
          ),
          Positioned(
            left: 226,
            top: 113,
            child: Container(
              width: 106,
              height: 3,
              decoration: const BoxDecoration(
                color: Color(0xFF739B4A),
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
            ),
          ),
          // Top-right sun badges Ellipse 173/172.
          Positioned(
            left: 316,
            top: 20,
            child: Container(
              width: 29,
              height: 29,
              decoration: const BoxDecoration(
                color: Color(0xFFDEEB7B),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            left: 320,
            top: 24,
            child: Container(
              width: 21,
              height: 21,
              decoration: const BoxDecoration(
                color: Color(0xFFFFE989),
                shape: BoxShape.circle,
              ),
            ),
          ),
          // Seedlings.
          const Positioned(
            left: 233,
            top: 83,
            child: Icon(Icons.spa, size: 29, color: Color(0xFF2E7D32)),
          ),
          const Positioned(
            left: 295,
            top: 93,
            child: Icon(Icons.spa, size: 23, color: Color(0xFF388E3C)),
          ),
          Positioned(
            left: 19,
            top: 15,
            child: Text(
              AppStrings.trOf(context, 'List more fresh\nproducts'),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                height: 16 / 14,
                letterSpacing: 0.14,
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
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                height: 13 / 10,
                letterSpacing: 0.1,
                color: Color(0x8A000000),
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
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0D3B20),
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 15,
                        height: 15,
                        decoration: const BoxDecoration(
                          color: Color(0xFFCAEA71),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.add,
                          size: 9,
                          color: Color(0xFF0D3B20),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          AppStrings.trOf(context, 'Add product'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            height: 1.2,
                          ),
                          softWrap: true,
                          maxLines: 2,
                          overflow: TextOverflow.visible,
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
    );
  }
}

class _PromoWave extends StatelessWidget {
  const _PromoWave({
    required this.width,
    required this.height,
    required this.color,
  });

  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.all(Radius.circular(height / 2)),
      ),
    );
  }
}
