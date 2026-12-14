import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/api_error.dart';
import '../data/currency.dart';
import '../data/order_store.dart';
import '../data/product_image_url.dart';
import '../data/product_store.dart';
import '../data/seller_product_repository.dart';
import '../data/seller_profile_store.dart';
import '../l10n/app_strings.dart';
import '../services/geo_service.dart';
import '../theme/app_colors.dart';
import '../widgets/app_navigation.dart';
import '../widgets/design_canvas.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';

typedef ProductShare = Future<void> Function(Product product);
typedef ProductUpdater = Future<Product> Function(Product product);
typedef ProductDeleter = Future<void> Function(String id);

/// Product Details — replica of Zeplin "Android Compact - 171"
/// (screen 6ad1b035a75614448d4a39f8).
///
/// Built against a 412x1564 artboard. Fit width, scroll vertically. When
/// [product] is supplied its image and details are rendered; otherwise the
/// original static design copy is kept.
class ProductDetailsScreen extends StatefulWidget {
  const ProductDetailsScreen({
    super.key,
    this.product,
    this.shareProduct,
    this.productUpdater,
    this.productDeleter,
  });

  final Product? product;
  final ProductShare? shareProduct;
  final ProductUpdater? productUpdater;
  final ProductDeleter? productDeleter;

  static const double designWidth = 412;

  /// 1564 + 52 for the Edit product button added above Delete product.
  static const double designHeight = 1616;
  static const double trimTop = 49;

  static const String shareBaseUrl = String.fromEnvironment(
    'SHARE_BASE_URL',
    defaultValue: 'https://sellerapp.example/products',
  );

  static Uri productShareUri(Product product) =>
      Uri.parse('$shareBaseUrl/${Uri.encodeComponent(product.id)}');

  static String productShareText(Product product) {
    return 'Check out ${product.name} on Seller App\n'
        '${product.priceLabel}/${product.unit} - ${product.quantityLabel}\n'
        '${productShareUri(product)}';
  }

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  late Product? _product;
  late bool _buyerPickupEnabled;
  late bool _deliveryEnabled;
  late final PageController _photoController;
  int _photoIndex = 0;

  @override
  void initState() {
    super.initState();
    _photoController = PageController();
    _loadProduct(widget.product);
  }

  @override
  void didUpdateWidget(ProductDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.product != widget.product) {
      _loadProduct(widget.product);
      if (_photoController.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _photoController.hasClients) {
            _photoController.jumpToPage(0);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _photoController.dispose();
    super.dispose();
  }

  void _loadProduct(Product? product) {
    _product = product;
    _buyerPickupEnabled = product?.buyerPickupEnabled ?? true;
    _deliveryEnabled = product?.deliveryEnabled ?? true;
    _photoIndex = 0;
  }

  void _toggleBuyerPickup() {
    final Product? product = _product;
    if (product == null) return;
    _saveToggle(
      product.copyWith(buyerPickupEnabled: !_buyerPickupEnabled),
      product,
    );
  }

  void _toggleDelivery() {
    final Product? product = _product;
    if (product == null) return;
    _saveToggle(product.copyWith(deliveryEnabled: !_deliveryEnabled), product);
  }

  Future<void> _saveToggle(Product next, Product previous) async {
    setState(() {
      _product = next;
      _buyerPickupEnabled = next.buyerPickupEnabled;
      _deliveryEnabled = next.deliveryEnabled;
    });
    ProductStore.instance.updateProduct(next);
    try {
      final Product saved = await (widget.productUpdater ?? _updateRemote)(
        next,
      );
      if (!mounted) return;
      setState(() {
        _product = saved;
        _buyerPickupEnabled = saved.buyerPickupEnabled;
        _deliveryEnabled = saved.deliveryEnabled;
      });
      ProductStore.instance.updateProduct(saved);
    } on ApiException catch (error) {
      if (!mounted) return;
      _restoreToggle(previous);
      _showError(error.message);
    } catch (_) {
      if (!mounted) return;
      _restoreToggle(previous);
      _showError('Could not update the product. Please try again.');
    }
  }

  void _restoreToggle(Product previous) {
    setState(() {
      _product = previous;
      _buyerPickupEnabled = previous.buyerPickupEnabled;
      _deliveryEnabled = previous.deliveryEnabled;
    });
    ProductStore.instance.updateProduct(previous);
  }

  Future<Product> _updateRemote(Product product) {
    return SellerProductRepository().updateProduct(product);
  }

  /// Opens the Add Products screen in edit mode for the current listing,
  /// then reloads this page from the store so the saved changes show up.
  Future<void> _openEditProduct() async {
    final Product? product = _product;
    if (product == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This sample product cannot be edited.')),
      );
      return;
    }
    await goToEditProduct(context, product);
    if (!mounted) return;
    Product? found;
    for (final Product item in ProductStore.instance.products) {
      if (item.id == product.id) {
        found = item;
        break;
      }
    }
    // Closing the form without saving keeps the same instance — nothing to
    // refresh in that case.
    if (found == null || identical(found, product)) return;
    final Product updated = found;
    setState(() => _loadProduct(updated));
    if (_photoController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _photoController.hasClients) {
          _photoController.jumpToPage(0);
        }
      });
    }
  }

  Future<void> _deleteProduct() async {
    final Product? product = _product;
    if (product == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This sample product cannot be deleted.')),
      );
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete product?'),
        content: Text('Remove ${product.name} from your listings?'),
        actions: [
          HoverPress.button(
            child: TextButton(
              key: const ValueKey('cancel-delete-product'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
          ),
          HoverPress.button(
            child: TextButton(
              key: const ValueKey('confirm-delete-product'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Delete'),
            ),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    try {
      await (widget.productDeleter ?? _deleteRemote)(product.id);
      if (!mounted) return;
      ProductStore.instance.removeProduct(product.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.trOf(context, 'Product deleted'))),
      );
      Navigator.of(context).maybePop();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } catch (_) {
      if (mounted) {
        _showError('Could not delete the product. Please try again.');
      }
    }
  }

  Future<void> _deleteRemote(String id) {
    // Photos are cleaned out of Supabase Storage alongside the row.
    final List<String> imageUrls = _product?.imageUrls ?? const <String>[];
    return SellerProductRepository().deleteProduct(id, imageUrls: imageUrls);
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _shareProduct(BuildContext buttonContext) async {
    final Product? product = _product;
    if (product == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This sample product cannot be shared.')),
      );
      return;
    }

    final ProductShare? shareProduct = widget.shareProduct;
    if (shareProduct != null) {
      await shareProduct(product);
      return;
    }

    final RenderBox? button = buttonContext.findRenderObject() as RenderBox?;
    final Rect? origin = button != null && button.hasSize
        ? Rect.fromPoints(
            button.localToGlobal(Offset.zero),
            button.localToGlobal(button.size.bottomRight(Offset.zero)),
          )
        : null;
    try {
      await SharePlus.instance.share(
        ShareParams(
          title: 'Share ${product.name}',
          subject: '${product.name} on Seller App',
          text: ProductDetailsScreen.productShareText(product),
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not share this product.')),
      );
    }
  }

  /// Delivered-order totals for one listing.
  ///
  /// Lines match by row id first and fall back to the product name, since
  /// `order_items.product_id` is numeric while product ids can be strings
  /// (and older rows only denormalised the name). Only delivered orders count
  /// as sold — pending/accepted/confirmed lines are not revenue yet.
  ({int orders, int units, double revenue}) _salesForProduct(Product product) {
    final String id = product.id.trim();
    final String name = product.name.trim().toLowerCase();
    int orders = 0;
    int units = 0;
    double revenue = 0;
    for (final Order order in OrderStore.instance.orders) {
      if (order.status != OrderStatus.delivered) continue;
      bool counted = false;
      for (final OrderItem item in order.items) {
        final bool sameId = id.isNotEmpty && item.productId.toString() == id;
        final bool sameName =
            name.isNotEmpty && item.productName.trim().toLowerCase() == name;
        if (!sameId && !sameName) continue;
        counted = true;
        units += item.quantity;
        revenue += item.lineTotal;
      }
      if (counted) orders++;
    }
    return (orders: orders, units: units, revenue: revenue);
  }

  @override
  Widget build(BuildContext context) {
    final Product? product = _product;
    final List<ProductPhoto> photos = product?.photos ?? const <ProductPhoto>[];
    final List<String> imageUrls = product?.imageUrls ?? const <String>[];
    debugPrint(
      '[product_details] build imageUrls=${imageUrls.length} photos=${photos.length} productId=${product?.id ?? "null"}',
    );
    final int photoIndicatorCount = product == null
        ? 3
        : photos.isNotEmpty
        ? photos.length
        : imageUrls.length;
    final int activePhotoIndex = _photoIndex < photoIndicatorCount
        ? _photoIndex
        : 0;
    final String category = product?.category ?? 'Vegetables';
    final String unit = product?.unit ?? 'kg';
    final String unitLabel = product == null
        ? 'Kilogram (kg)'
        : 'Kilogram ($unit)';
    final String subtitle = product == null
        ? 'Vegetables, salem, Tamil Nadu'
        : '${product.category}, ${product.quantityLabel}';
    final String rawDescription = product?.description.trim() ?? '';
    final String generatedSubtitle = product == null
        ? ''
        : '${product.category}, ${product.quantityLabel}';
    final bool descriptionLooksGenerated =
        rawDescription.isNotEmpty &&
        (rawDescription == generatedSubtitle ||
            rawDescription == product?.quantityLabel);
    final String description = product == null
        ? 'Farm-fresh tomatoes, hand-picked every\n'
              'morning from our fields in Salem, Firm, juicy\n'
              'and packed with care.'
        : rawDescription.isEmpty || descriptionLooksGenerated
        ? 'No description added yet.'
        : rawDescription;

    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: DesignCanvas(
          designWidth: ProductDetailsScreen.designWidth,
          designHeight: ProductDetailsScreen.designHeight,
          trimTop: ProductDetailsScreen.trimTop,
          child: Stack(
            children: [
              Positioned(
                left: 22,
                top: 137,
                width: 363.5,
                height: 251.5,
                child: ClipRRect(
                  key: const ValueKey('product-details-photo'),
                  borderRadius: const BorderRadius.all(Radius.circular(25)),
                  child: product == null
                      ? const Image(
                          image: AssetImage('assets/product_details/photo.png'),
                          fit: BoxFit.cover,
                        )
                      : photos.isNotEmpty
                      ? PageView.builder(
                          key: const ValueKey('product-details-photo-carousel'),
                          controller: _photoController,
                          itemCount: photos.length,
                          onPageChanged: (index) {
                            setState(() => _photoIndex = index);
                          },
                          itemBuilder: (context, index) => Image.memory(
                            photos[index].bytes,
                            fit: BoxFit.cover,
                          ),
                        )
                      : imageUrls.isNotEmpty
                      ? PageView.builder(
                          key: const ValueKey('product-details-photo-carousel'),
                          controller: _photoController,
                          itemCount: imageUrls.length,
                          onPageChanged: (index) {
                            setState(() => _photoIndex = index);
                          },
                          itemBuilder: (context, index) => Image.network(
                            // Hero image: ~364 logical px wide, so ask the
                            // CDN for a 1000px copy that stays sharp on
                            // high-DPR screens without shipping the original.
                            optimizeProductImageUrl(
                              imageUrls[index],
                              width: 1000,
                            ),
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              debugPrint(
                                '[product_details] Image.network error index=$index url=${imageUrls[index]} error=$error',
                              );
                              return _photoFallback(category);
                            },
                            loadingBuilder: (context, child, progress) {
                              if (progress == null) {
                                debugPrint(
                                  '[product_details] Image.network loaded index=$index url=${imageUrls[index]}',
                                );
                                return child;
                              }
                              debugPrint(
                                '[product_details] Image.network loading index=$index loaded=${progress.cumulativeBytesLoaded}/${progress.expectedTotalBytes}',
                              );
                              return _photoFallback(category);
                            },
                          ),
                        )
                      : Container(
                          color: _categoryColor(category),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.eco_outlined,
                            size: 72,
                            color: Color(0xCCFFFFFF),
                          ),
                        ),
                ),
              ),
              if (product == null) ...[
                Positioned(
                  left: 170,
                  top: 405,
                  width: 43.5,
                  height: 10,
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Color(0xFF2E8B4B),
                      borderRadius: BorderRadius.all(Radius.circular(5)),
                    ),
                  ),
                ),
                const Positioned(
                  left: 218,
                  top: 405.25,
                  child: _Dot(size: 9.5, color: Color(0xFFD5DDC8)),
                ),
                const Positioned(
                  left: 232.5,
                  top: 405.25,
                  child: _Dot(size: 9.5, color: Color(0xFFD5DDC8)),
                ),
              ] else if (photoIndicatorCount > 0)
                Positioned(
                  left: 22,
                  top: 405,
                  width: 363.5,
                  height: 10,
                  child: Row(
                    key: const ValueKey('product-photo-indicators'),
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 4.5,
                    children: [
                      for (int index = 0; index < photoIndicatorCount; index++)
                        AnimatedContainer(
                          key: ValueKey('product-photo-indicator-$index'),
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOut,
                          width: index == activePhotoIndex ? 43.5 : 9.5,
                          height: index == activePhotoIndex ? 10 : 9.5,
                          decoration: BoxDecoration(
                            color: index == activePhotoIndex
                                ? const Color(0xFF2E8B4B)
                                : const Color(0xFFD5DDC8),
                            borderRadius: const BorderRadius.all(
                              Radius.circular(5),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Positioned(
                left: 22,
                top: 484,
                width: 368,
                height: 289,
                child: _Card(
                  radius: 18.5,
                  shadow: const [
                    BoxShadow(color: Color(0x2D000000), blurRadius: 8),
                  ],
                ),
              ),
              Positioned(
                left: 22,
                top: 787,
                width: 368,
                height: 256,
                child: _Card(
                  radius: 18,
                  shadow: const [
                    BoxShadow(color: Color(0x33000000), blurRadius: 12),
                  ],
                ),
              ),
              Positioned(
                left: 25,
                top: 1056,
                width: 362,
                height: 150,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFE3F1CC),
                    borderRadius: const BorderRadius.all(Radius.circular(16.5)),
                    border: Border.all(color: const Color(0xFFD1DEBC)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0D000000),
                        offset: Offset(0, 11),
                        blurRadius: 28,
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 25,
                top: 1219,
                width: 362,
                height: 167,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEFEFE),
                    borderRadius: const BorderRadius.all(Radius.circular(17)),
                    border: Border.all(color: const Color(0xFFEAEAEA)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1C000000),
                        offset: Offset(0, 1),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                ),
              ),
              // Edit product — same 362x53 pill as Delete, in green so the
              // destructive action stays visually secondary.
              Positioned(
                left: 27,
                top: 1404,
                width: 362,
                height: 53,
                child: GestureDetector(
                  key: const ValueKey('edit-product'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _openEditProduct,
                  child: HoverPress.button(
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE3F1CC),
                        borderRadius: const BorderRadius.all(
                          Radius.circular(22.5),
                        ),
                        border: Border.all(color: const Color(0xFFD1DEBC)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.edit_outlined,
                            size: 15,
                            color: Color(0xFF0F4324),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            AppStrings.trOf(context, 'Edit product'),
                            style: _Styles.editLabel,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 27,
                top: 1475,
                width: 362,
                height: 53,
                child: GestureDetector(
                  key: const ValueKey('delete-product'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _deleteProduct,
                  child: HoverPress.button(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFE1DA),
                              borderRadius: const BorderRadius.all(
                                Radius.circular(22.5),
                              ),
                              border: Border.all(
                                color: const Color(0xFFEBCFC9),
                              ),
                            ),
                          ),
                        ),
                        const Positioned(
                          left: 122,
                          top: 21.7,
                          width: 11,
                          height: 12.5,
                          child: Image(
                            image: AssetImage(
                              'assets/product_details/ic_trash.png',
                            ),
                          ),
                        ),
                        const Positioned(
                          left: 140.5,
                          top: 17.8,
                          child: Text(
                            'Delete product',
                            style: _Styles.deleteLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 25,
                top: 1546,
                width: 362,
                height: 53,
                child: GestureDetector(
                  key: const ValueKey('product-details-back'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: HoverPress.button(
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(21),
                        ),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0F4324), Color(0xFF28AA59)],
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x38000000),
                            offset: Offset(0, 14),
                            blurRadius: 28,
                          ),
                        ],
                      ),
                      child: const Text(
                        'Go back to order',
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (product == null) ...[
                const _Text(
                  'Fresh Tomatoes',
                  _Styles.productName,
                  left: 27.5,
                  top: 428.1,
                ),
                const _Text('₹48', _Styles.price, left: 325, top: 428.5),
                const _Text('/kg', _Styles.perKg, left: 366.5, top: 439.1),
                const _Text(
                  'Vegetables, salem, Tamil Nadu',
                  _Styles.subtitle,
                  left: 28.5,
                  top: 453.2,
                ),
              ] else ...[
                _Text(
                  product.name,
                  _Styles.productName,
                  left: 27.5,
                  top: 428.1,
                  width: 250,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.start,
                ),
                _DynamicPrice(price: product.priceLabel, unit: product.unit),
                _Text(
                  subtitle,
                  _Styles.subtitle,
                  left: 28.5,
                  top: 453.2,
                  width: 340,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.start,
                ),
              ],
              const _Text('Details', _Styles.cardTitle, left: 44, top: 498.2),
              const _Tile('tile_price', left: 44, top: 539),
              const _Tile('tile_category', left: 44, top: 599),
              const _Tile('tile_unit', left: 44, top: 658),
              const _Tile('tile_location', left: 44, top: 717),
              _Text(
                'Price per $unit',
                _Styles.rowLabel,
                left: 88.5,
                top: 540.7,
              ),
              _Text(
                product?.priceLabel ?? '₹48',
                _Styles.rowValue,
                left: 89,
                top: 554.8,
                width: 220,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.start,
              ),
              const _Text('Category', _Styles.rowLabel, left: 88.5, top: 599.7),
              _Text(
                category,
                _Styles.rowValueWide,
                left: 89,
                top: 614.2,
                width: 240,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.start,
              ),
              const _Text('Unit', _Styles.rowLabel, left: 88.5, top: 658.7),
              _Text(
                unitLabel,
                _Styles.rowValue,
                left: 89,
                top: 672.8,
                width: 240,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.start,
              ),
              const _Text(
                'Pickup location',
                _Styles.rowLabel,
                left: 88.5,
                top: 717.7,
              ),
              _Text(
                SellerProfileStore.instance.displayLocation,
                _Styles.rowValue,
                left: 89,
                top: 731.8,
                width: 240,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.start,
              ),
              const _Text(
                'Performance',
                _Styles.cardTitle,
                left: 44,
                top: 802.2,
              ),
              if (product == null) ...[
                const Positioned(
                  left: 137,
                  top: 853,
                  width: 122,
                  height: 66,
                  child: Image(
                    image: AssetImage('assets/product_details/illus.png'),
                  ),
                ),
                const _Text(
                  'Your first buyers are on their way',
                  _Styles.headline,
                  left: 25.5,
                  top: 925.8,
                  width: 368,
                ),
                const _Text(
                  'No views or orders yet. Share the listing to speed\n'
                  'things up.',
                  _Styles.perfBody,
                  left: 25.5,
                  top: 945.4,
                  width: 368,
                ),
              ] else
                Positioned(
                  left: 25,
                  top: 845,
                  width: 362,
                  child: ListenableBuilder(
                    listenable: OrderStore.instance,
                    builder: (context, _) {
                      final ({int orders, int units, double revenue}) sales =
                          _salesForProduct(product);
                      if (sales.orders == 0) {
                        return const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 74,
                              child: Image(
                                image: AssetImage(
                                  'assets/product_details/illus.png',
                                ),
                              ),
                            ),
                            Text(
                              'Your first buyers are on their way',
                              style: _Styles.headline,
                              textAlign: TextAlign.center,
                            ),
                            SizedBox(height: 6),
                            Text(
                              'No orders yet. Share the listing to speed\n'
                              'things up.',
                              style: _Styles.perfBody,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        );
                      }
                      return Column(
                        key: const ValueKey('product-performance-sales'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _PerfStat(
                                  value: '${sales.units}',
                                  label: 'Units sold',
                                ),
                              ),
                              const _PerfDivider(),
                              Expanded(
                                child: _PerfStat(
                                  value: '${sales.orders}',
                                  label: 'Orders',
                                ),
                              ),
                              const _PerfDivider(),
                              Expanded(
                                child: _PerfStat(
                                  value: formatCurrency(
                                    sales.revenue,
                                    countryCode:
                                        GeoService.instance.countryCode,
                                  ),
                                  label: 'Revenue',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Counted from delivered orders in My Orders',
                            style: _Styles.perfBody,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              Positioned(
                left: 143,
                top: 992,
                width: 127,
                height: 28,
                child: Builder(
                  builder: (buttonContext) => GestureDetector(
                    key: const ValueKey('share-product'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _shareProduct(buttonContext),
                    child: HoverPress.button(
                      child: Container(
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: Color(0xFFC6E96D),
                          borderRadius: BorderRadius.all(Radius.circular(14)),
                        ),
                        child: const Text(
                          'Share',
                          style: TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0,
                            color: Color(0xFF0D3B25),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const _Text(
                'About this product',
                _Styles.cardTitle,
                left: 46.5,
                top: 1072.2,
              ),
              if (product == null)
                const _Text(
                  'Farm-fresh tomatoes, hand-picked every\n'
                  'morning from our fields in Salem, Firm, juicy\n'
                  'and packed with care.',
                  _Styles.aboutBody,
                  left: 46,
                  top: 1110.3,
                )
              else
                _Text(
                  description,
                  _Styles.aboutBody,
                  left: 46,
                  top: 1110.3,
                  width: 316,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.start,
                ),
              const _Text(
                'How buyers get orders',
                _Styles.cardTitle,
                left: 47,
                top: 1234.7,
              ),
              const _Tile('tile_pickup', left: 46, top: 1275),
              const _Tile('tile_delivery', left: 46, top: 1333),
              const _Text(
                'Buyer Pickup',
                _Styles.buyerTitle,
                left: 91,
                top: 1276.2,
              ),
              const _Text(
                'Buyers collect from your location',
                _Styles.buyerSub,
                left: 91,
                top: 1293.1,
              ),
              const _Text(
                'Delivery',
                _Styles.buyerTitle,
                left: 91,
                top: 1334.2,
              ),
              const _Text(
                'You delivery to the buyer',
                _Styles.buyerSub,
                left: 90.5,
                top: 1351.6,
              ),
              Positioned(
                left: 47,
                top: 1321,
                width: 321.5,
                height: 1,
                child: Container(color: const Color(0xFFECECEC)),
              ),
              _Toggle(
                key: const ValueKey('buyer-pickup-toggle'),
                left: 329,
                top: 1282,
                isOn: _buyerPickupEnabled,
                onTap: _toggleBuyerPickup,
              ),
              _Toggle(
                key: const ValueKey('delivery-toggle'),
                left: 329,
                top: 1341,
                isOn: _deliveryEnabled,
                onTap: _toggleDelivery,
              ),
              Positioned(
                left: 0,
                top: 73,
                child: PageHeader(
                  title: AppStrings.trOf(context, 'Product Details'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _photoFallback(String category) {
  return Container(
    color: _categoryColor(category),
    alignment: Alignment.center,
    child: const Icon(Icons.eco_outlined, size: 72, color: Color(0xCCFFFFFF)),
  );
}

Color _categoryColor(String category) {
  switch (category) {
    case 'Fruits':
      return const Color(0xFFE2A84B);
    case 'Grains & pulses':
      return const Color(0xFFB89B5E);
    default:
      return const Color(0xFF7BAE5A);
  }
}

class _DynamicPrice extends StatelessWidget {
  const _DynamicPrice({required this.price, required this.unit});

  final String price;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 283,
      top: 428.5,
      width: 103,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(price, style: _Styles.price),
            const SizedBox(width: 2),
            Text('/$unit', style: _Styles.perKg),
          ],
        ),
      ),
    );
  }
}

class _Styles {
  static const TextStyle productName = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    color: Color(0xFF0D3B20),
  );

  static const TextStyle price = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 21,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.5,
    color: Color(0xFF0D3B20),
  );

  static const TextStyle perKg = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 10.5,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    color: Color(0xFF82837F),
  );

  static const TextStyle subtitle = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 13,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    color: Color(0xFF82837F),
  );

  static const TextStyle cardTitle = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    color: Color(0xFF000000),
  );

  static const TextStyle rowLabel = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 13,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    color: Color(0xFF858585),
  );

  static const TextStyle rowValue = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    color: Color(0xFF0D3B20),
  );

  static const TextStyle rowValueWide = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 15.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    color: Color(0xFF0D3B20),
  );

  static const TextStyle headline = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 12.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.5,
    color: Color(0xFF0F2418),
  );

  static const TextStyle perfBody = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 11.5,
    fontWeight: FontWeight.w400,
    height: 1.43478,
    letterSpacing: 0,
    color: Color(0xFF95A09B),
  );

  static const TextStyle aboutBody = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 14.5,
    fontWeight: FontWeight.w400,
    height: 1.46552,
    letterSpacing: 0.25,
    color: Color(0xFF767E6A),
  );

  static const TextStyle buyerTitle = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 13,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    color: Color(0xFF000000),
  );

  static const TextStyle buyerSub = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 10.5,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.25,
    color: Color(0xFF848484),
  );

  static const TextStyle deleteLabel = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.25,
    color: Color(0xFFD34B3D),
  );

  static const TextStyle editLabel = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.25,
    color: Color(0xFF0F4324),
  );
}

class _Text extends StatelessWidget {
  const _Text(
    this.text,
    this.style, {
    required this.left,
    required this.top,
    this.width,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  final String text;
  final TextStyle style;
  final double left;
  final double top;
  final double? width;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final Widget child = Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textAlign:
          textAlign ?? (width == null ? TextAlign.start : TextAlign.center),
    );
    return Positioned(left: left, top: top, width: width, child: child);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.radius, required this.shadow});

  final double radius;
  final List<BoxShadow> shadow;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.all(Radius.circular(radius)),
        border: Border.all(color: const Color(0xFFEDEDED)),
        boxShadow: shadow,
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.asset, {required this.left, required this.top});

  final String asset;
  final double left;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: top,
      width: 34,
      height: 34,
      child: Image(image: AssetImage('assets/product_details/$asset.png')),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// One figure in the product Performance card (units sold / orders / revenue).
class _PerfStat extends StatelessWidget {
  const _PerfStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 30,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F4324),
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _Styles.perfBody,
        ),
      ],
    );
  }
}

class _PerfDivider extends StatelessWidget {
  const _PerfDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 34,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: const Color(0xFFD1DEBC),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    super.key,
    required this.left,
    required this.top,
    required this.isOn,
    required this.onTap,
  });

  final double left;
  final double top;
  final bool isOn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: top,
      width: 40,
      height: 18,
      child: Semantics(
        toggled: isOn,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: HoverPress.control(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                color: isOn ? const Color(0xFF2E8B4B) : const Color(0xFFD5DCD6),
                borderRadius: const BorderRadius.all(Radius.circular(9)),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                alignment: isOn ? Alignment.centerRight : Alignment.centerLeft,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 1.75),
                  child: _Dot(size: 14.5, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
