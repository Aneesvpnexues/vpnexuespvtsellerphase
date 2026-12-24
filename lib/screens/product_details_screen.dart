

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../data/api_error.dart';
import '../data/product_image_url.dart';
import '../data/product_store.dart';
import '../data/seller_product_repository.dart';
import '../data/seller_profile_store.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../widgets/app_navigation.dart';
import '../widgets/hover_press.dart';

import '../widgets/app_notice.dart';
typedef ProductShare = Future<void> Function(Product product);
typedef ProductUpdater = Future<Product> Function(Product product);
typedef ProductDeleter = Future<void> Function(String id);

/// Product Details.
///
/// Flow layout (no fixed artboard): a full-width photo hero with floating
/// back button, then the listing summary, details, performance, description,
/// fulfilment toggles and actions. Everything scales with the screen width
/// and grows with the content (long names, descriptions, larger fonts).
///
/// When [product] is null the original static sample copy is shown.
class ProductDetailsScreen extends StatefulWidget {
  const ProductDetailsScreen({
    super.key,
    this.product,
    this.backLabel,
    this.shareProduct,
    this.productUpdater,
    this.productDeleter,
  });

  final Product? product;
  final String? backLabel;
  final ProductShare? shareProduct;
  final ProductUpdater? productUpdater;
  final ProductDeleter? productDeleter;

  // Legacy artboard constants, kept so existing references keep compiling.
  static const double designWidth = 412;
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
      _resetPhotoPage();
    }
  }

  @override
  void dispose() {
    _photoController.dispose();
    super.dispose();
  }

  void _resetPhotoPage() {
    if (!_photoController.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _photoController.hasClients) {
        _photoController.jumpToPage(0);
      }
    });
  }

  void _loadProduct(Product? product) {
    _product = product;
    _buyerPickupEnabled = product?.buyerPickupEnabled ?? true;
    _deliveryEnabled = product?.deliveryEnabled ?? true;
    _photoIndex = 0;
  }

  // ---------------------------------------------------------------------------
  // Actions (unchanged behaviour)
  // ---------------------------------------------------------------------------

  void _toggleBuyerPickup() {
    final Product? product = _product;
    if (product == null) return;
    final bool nextBuyerPickup = !_buyerPickupEnabled;
    if (product.status == ProductStatus.active &&
        !nextBuyerPickup &&
        !_deliveryEnabled) {
      _showError(
        AppStrings.trOf(
          context,
          'At least one delivery method is required for an active listing.',
        ),
      );
      return;
    }
    _saveToggle(
      product.copyWith(buyerPickupEnabled: nextBuyerPickup),
      product,
    );
  }

  void _toggleDelivery() {
    final Product? product = _product;
    if (product == null) return;
    final bool nextDelivery = !_deliveryEnabled;
    if (product.status == ProductStatus.active &&
        !_buyerPickupEnabled &&
        !nextDelivery) {
      _showError(
        AppStrings.trOf(
          context,
          'At least one delivery method is required for an active listing.',
        ),
      );
      return;
    }
    _saveToggle(product.copyWith(deliveryEnabled: nextDelivery), product);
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
      AppNotice.show(context, 'This sample product cannot be edited.');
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
    _resetPhotoPage();
  }

  Future<void> _deleteProduct() async {
    final Product? product = _product;
    if (product == null) {
      AppNotice.show(context, 'This sample product cannot be deleted.');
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
      AppNotice.show(context, AppStrings.trOf(context, 'Product deleted'));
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
    AppNotice.show(context, message);
  }

  Future<void> _shareProduct(BuildContext buttonContext) async {
    final Product? product = _product;
    if (product == null) {
      AppNotice.show(context, 'This sample product cannot be shared.');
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
      AppNotice.show(context, 'Could not share this product.');
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  static const double _toolbarHeight = 68;

  @override
  Widget build(BuildContext context) {
    final Product? product = _product;
    final List<ProductPhoto> photos = product?.photos ?? const <ProductPhoto>[];
    final List<String> imageUrls = product?.imageUrls ?? const <String>[];

    final int photoCount = product == null
        ? 3
        : imageUrls.where((String url) => url.trim().isNotEmpty).length +
            photos.length;
    final int activePhoto = _photoIndex < photoCount ? _photoIndex : 0;

    final String category = product?.category ?? 'Vegetables';
    final String unit = product?.unit ?? 'kg';
    final String unitLabel = product == null
        ? 'Kilogram (kg)'
        : 'Kilogram ($unit)';
    final String name = product?.name ?? 'Fresh Tomatoes';
    final String priceLabel = product?.priceLabel ?? '₹48';
    final String subtitle = product == null
        ? 'Vegetables, salem, Tamil Nadu'
        : '${product.category}, ${product.quantityLabel}';

    final String rawDescription = product?.description.trim() ?? '';
    final bool descriptionLooksGenerated =
        rawDescription.isNotEmpty &&
        (rawDescription == subtitle ||
            rawDescription == product?.quantityLabel);
    final bool hasDescription =
        product == null ||
        (rawDescription.isNotEmpty && !descriptionLooksGenerated);
    final String description = product == null
        ? 'Farm-fresh tomatoes, hand-picked every morning from our fields in '
              'Salem. Firm, juicy and packed with care.'
        : hasDescription
        ? rawDescription
        : 'No description added yet.';

    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double contentWidth = screenWidth > 640 ? 640 : screenWidth;
    final double expandedHeight = contentWidth / 1.08;
    final double topInset = MediaQuery.paddingOf(context).top;

    final Widget media = _buildMedia(
      product: product,
      photos: photos,
      imageUrls: imageUrls,
      category: category,
    );

    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                pinned: true,
                automaticallyImplyLeading: false,
                toolbarHeight: _toolbarHeight,
                expandedHeight: expandedHeight,
                elevation: 0,
                scrolledUnderElevation: 0,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                flexibleSpace: LayoutBuilder(
                  builder: (context, constraints) {
                    final double minH = topInset + _toolbarHeight;
                    final double maxH = topInset + expandedHeight;
                    final double t =
                        ((constraints.maxHeight - minH) / (maxH - minH))
                            .clamp(0.0, 1.0);
                    return _buildCollapsingHeader(
                      context,
                      t: t,
                      topInset: topInset,
                      media: media,
                      product: product,
                      name: name,
                      subtitle: subtitle,
                      priceLabel: priceLabel,
                      unit: unit,
                      category: category,
                      photoCount: photoCount,
                      activePhoto: activePhoto,
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                      child: _TitleBlock(
                        name: name,
                        subtitle: subtitle,
                        price: priceLabel,
                        unit: unit,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _buildBody(
                        context,
                        unit: unit,
                        unitLabel: unitLabel,
                        category: category,
                        priceLabel: priceLabel,
                        description: description,
                        hasDescription: hasDescription,
                      ),
                    ),
                    SizedBox(
                      height: 28 + MediaQuery.paddingOf(context).bottom,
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

  Widget _buildBody(
    BuildContext context, {
    required String unit,
    required String unitLabel,
    required String category,
    required String priceLabel,
    required String description,
    required bool hasDescription,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionCard(
          title: AppStrings.trOf(context, 'Details'),
          child: _DetailsGrid(
            priceLabel: 'Price per $unit',
            price: priceLabel,
            category: category,
            unitLabel: unitLabel,
            location: SellerProfileStore.instance.displayLocation,
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: AppStrings.trOf(context, 'Performance'),
          child: _PerformanceBody(onShare: _shareProduct),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: AppStrings.trOf(context, 'About this product'),
          color: _C.softGreen,
          borderColor: _C.softGreenBorder,
          child: Text(
            description,
            style: hasDescription
                ? _T.body
                : _T.body.copyWith(
                    fontStyle: FontStyle.italic,
                    color: _C.muted,
                  ),
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: AppStrings.trOf(context, 'How buyers get orders'),
          child: Column(
            children: [
              _FulfilmentRow(
                toggleKey: const ValueKey('buyer-pickup-toggle'),
                icon: Icons.storefront_outlined,
                title: AppStrings.trOf(context, 'Buyer Pickup'),
                subtitle: AppStrings.trOf(
                  context,
                  'Buyers collect from your location',
                ),
                isOn: _buyerPickupEnabled,
                onTap: _toggleBuyerPickup,
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: _C.divider),
              ),
              _FulfilmentRow(
                toggleKey: const ValueKey('delivery-toggle'),
                icon: Icons.local_shipping_outlined,
                title: AppStrings.trOf(context, 'Delivery'),
                subtitle: AppStrings.trOf(
                  context,
                  'You deliver to the buyer',
                ),
                isOn: _deliveryEnabled,
                onTap: _toggleDelivery,
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: _ActionButton(
                key: const ValueKey('edit-product'),
                icon: Icons.edit_outlined,
                label: AppStrings.trOf(context, 'Edit product'),
                background: _C.softGreen,
                border: _C.softGreenBorder,
                foreground: _C.deepGreen,
                onTap: _openEditProduct,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ActionButton(
                key: const ValueKey('delete-product'),
                icon: Icons.delete_outline_rounded,
                label: AppStrings.trOf(context, 'Delete product'),
                background: _C.dangerBg,
                border: _C.dangerBorder,
                foreground: _C.danger,
                onTap: _deleteProduct,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        GestureDetector(
          key: const ValueKey('product-details-back'),
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).maybePop(),
          child: HoverPress.button(
            child: Container(
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: const LinearGradient(
                  colors: [_C.deepGreen, Color(0xFF28AA59)],
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x330F4324),
                    offset: Offset(0, 8),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: Text(
                AppStrings.trOf(
                  context,
                  (widget.backLabel?.trim().isNotEmpty ?? false)
                      ? widget.backLabel!.trim()
                      : 'Go back',
                ),
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Collapsing header
  //
  // t = 1 -> fully expanded (big photo, floating back button + page title)
  // t = 0 -> collapsed (solid bar: back, page label, thumbnail, name, price)
  // ---------------------------------------------------------------------------

  Widget _buildMedia({
    required Product? product,
    required List<ProductPhoto> photos,
    required List<String> imageUrls,
    required String category,
  }) {
    if (product == null) {
      return const Image(
        image: AssetImage('assets/product_details/photo.png'),
        fit: BoxFit.cover,
      );
    }
    final List<String> urls = imageUrls
        .where((String url) => url.trim().isNotEmpty)
        .toList(growable: false);
    final int total = urls.length + photos.length;
    if (total > 0) {
      return PageView.builder(
        key: const ValueKey('product-details-photo-carousel'),
        controller: _photoController,
        itemCount: total,
        onPageChanged: (index) => setState(() => _photoIndex = index),
        itemBuilder: (context, index) {
          if (index < urls.length) {
            final String url = urls[index];
            return Image.network(
              // Hero image is full-width, so ask the CDN for a 1000px copy that
              // stays sharp on high-DPR screens without shipping the original.
              optimizeProductImageUrl(url, width: 1000),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                debugPrint(
                  '[product_details] Image.network error index=$index url=$url error=$error',
                );
                return _photoFallback(context, category);
              },
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return _photoFallback(context, category, loading: true);
              },
            );
          }
          final ProductPhoto photo = photos[index - urls.length];
          return Image.memory(photo.bytes, fit: BoxFit.cover);
        },
      );
    }
    return _photoFallback(context, category);
  }

  /// Small square thumbnail used in the collapsed bar.
  Widget _buildThumb(
    BuildContext context, {
    required Product? product,
    required String category,
  }) {
    Widget child;
    if (product == null) {
      child = const Image(
        image: AssetImage('assets/product_details/photo.png'),
        fit: BoxFit.cover,
      );
    } else if (product.photos.isNotEmpty) {
      child = Image.memory(product.photos.first.bytes, fit: BoxFit.cover);
    } else if (product.imageUrls.isNotEmpty) {
      child = Image.network(
        optimizeProductImageUrl(product.imageUrls.first, width: 160),
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) =>
            ColoredBox(color: _categoryColor(category)),
      );
    } else {
      child = ColoredBox(color: _categoryColor(category));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(width: 42, height: 42, child: child),
    );
  }

  Widget _buildCollapsingHeader(
    BuildContext context, {
    required double t,
    required double topInset,
    required Widget media,
    required Product? product,
    required String name,
    required String subtitle,
    required String priceLabel,
    required String unit,
    required String category,
    required int photoCount,
    required int activePhoto,
  }) {
    // Cross-fade windows.
    final double collapsedOpacity = ((0.45 - t) / 0.3).clamp(0.0, 1.0);
    final double expandedChromeOpacity = ((t - 0.35) / 0.4).clamp(0.0, 1.0);
    final double indicatorOpacity = ((t - 0.5) / 0.3).clamp(0.0, 1.0);
    final double radius = 32 * t;
    final bool collapsed = t < 0.45;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: collapsed
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Photo hero.
          ClipRRect(
            key: const ValueKey('product-details-photo'),
            borderRadius: BorderRadius.vertical(
              bottom: Radius.circular(radius),
            ),
            child: media,
          ),
          // Top scrim so the floating header stays legible on any photo.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: topInset + 96,
            child: IgnorePointer(
              child: Opacity(
                opacity: expandedChromeOpacity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.38),
                        Colors.black.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Solid bar that takes over once the photo has collapsed.
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: collapsedOpacity,
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x1A000000),
                        offset: Offset(0, 2),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Expanded: "Product Details" title pill.
          Positioned(
            left: 72,
            top: topInset + (_toolbarHeight - 36) / 2,
            child: IgnorePointer(
              child: Opacity(
                opacity: expandedChromeOpacity,
                child: Container(
                  height: 36,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    AppStrings.trOf(context, 'Product Details'),
                    style: const TextStyle(
                      fontFamily: 'Roboto',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: _C.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Collapsed: page label + thumbnail + name/category + price.
          Positioned(
            left: 68,
            right: 16,
            top: topInset,
            height: _toolbarHeight,
            child: IgnorePointer(
              ignoring: collapsedOpacity < 0.5,
              child: Opacity(
                opacity: collapsedOpacity,
                child: Row(
                  children: [
                    _buildThumb(context, product: product, category: category),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppStrings.trOf(context, 'Product Details'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 11.5,
                              color: _C.muted,
                            ),
                          ),
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: _C.ink,
                            ),
                          ),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 11.5,
                              color: _C.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _C.tileIcon,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: priceLabel,
                              style: _T.price.copyWith(fontSize: 14),
                            ),
                            TextSpan(
                              text: '/$unit',
                              style: _T.unit.copyWith(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Photo indicators (expanded only).
          if (photoCount > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: IgnorePointer(
                child: Opacity(
                  opacity: indicatorOpacity,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        key: const ValueKey('product-photo-indicators'),
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          for (int index = 0; index < photoCount; index++)
                            AnimatedContainer(
                              key: ValueKey('product-photo-indicator-$index'),
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOut,
                              width: index == activePhoto ? 24 : 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: index == activePhoto
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          // Back button — always visible, restyles as the header collapses.
          Positioned(
            left: 16,
            top: topInset + (_toolbarHeight - 26) / 2,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).maybePop(),
              child: HoverPress.button(
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: Color.lerp(_C.tile, Colors.white, t),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color.fromRGBO(0, 0, 0, 0.15 * t),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.arrow_back_rounded,
                    size: 14,
                    color: _C.ink,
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

// -----------------------------------------------------------------------------
// Tokens
// -----------------------------------------------------------------------------

class _C {
  static const Color ink = Color(0xFF0D3B20);
  static const Color deepGreen = Color(0xFF0F4324);
  static const Color green = Color(0xFF2E8B4B);
  static const Color muted = Color(0xFF82837F);
  static const Color label = Color(0xFF858585);
  static const Color divider = Color(0xFFECECEC);
  static const Color cardBorder = Color(0xFFEDEDED);
  static const Color tile = Color(0xFFF5F9EE);
  static const Color tileIcon = Color(0xFFE3F1CC);
  static const Color softGreen = Color(0xFFEEF6DF);
  static const Color softGreenBorder = Color(0xFFD1DEBC);
  static const Color lime = Color(0xFFC6E96D);
  static const Color danger = Color(0xFFD34B3D);
  static const Color dangerBg = Color(0xFFFFE9E4);
  static const Color dangerBorder = Color(0xFFEBCFC9);
}

class _T {
  static const TextStyle name = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 24,
    height: 1.2,
    fontWeight: FontWeight.w800,
    color: _C.ink,
  );
  static const TextStyle price = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 24,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.5,
    color: _C.ink,
  );
  static const TextStyle unit = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 13,
    color: _C.muted,
  );
  static const TextStyle subtitle = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 14,
    color: _C.muted,
  );
  static const TextStyle sectionTitle = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 17,
    fontWeight: FontWeight.w700,
    color: Colors.black,
  );
  static const TextStyle rowLabel = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 12.5,
    color: _C.label,
  );
  static const TextStyle rowValue = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 15,
    height: 1.25,
    fontWeight: FontWeight.w700,
    color: _C.ink,
  );
  static const TextStyle body = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 14.5,
    height: 1.5,
    letterSpacing: 0.2,
    color: Color(0xFF5E6653),
  );
  static const TextStyle headline = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: Color(0xFF0F2418),
  );
  static const TextStyle perfBody = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 13,
    height: 1.45,
    color: Color(0xFF8A9690),
  );
}

// -----------------------------------------------------------------------------
// Pieces
// -----------------------------------------------------------------------------

Widget _photoFallback(
  BuildContext context,
  String category, {
  bool loading = false,
}) {
  return Container(
    color: _categoryColor(category),
    alignment: Alignment.center,
    child: loading
        ? const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Color(0xE6FFFFFF),
            ),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.image_not_supported_outlined,
                size: 56,
                color: Color(0xCCFFFFFF),
              ),
              const SizedBox(height: 8),
              Text(
                AppStrings.trOf(context, 'No image'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xE6FFFFFF),
                ),
              ),
            ],
          ),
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

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.name,
    required this.subtitle,
    required this.price,
    required this.unit,
  });

  final String name;
  final String subtitle;
  final String price;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _T.name,
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.inventory_2_outlined, size: 15, color: _C.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _T.subtitle,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: _C.tileIcon,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: price, style: _T.price.copyWith(fontSize: 20)),
                TextSpan(text: ' /$unit', style: _T.unit),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.child,
    this.color = Colors.white,
    this.borderColor = _C.cardBorder,
  });

  final String title;
  final Widget child;
  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: borderColor),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            offset: Offset(0, 4),
            blurRadius: 16,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: _T.sectionTitle),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _DetailsGrid extends StatelessWidget {
  const _DetailsGrid({
    required this.priceLabel,
    required this.price,
    required this.category,
    required this.unitLabel,
    required this.location,
  });

  final String priceLabel;
  final String price;
  final String category;
  final String unitLabel;
  final String location;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _InfoTile(
                  icon: Icons.sell_outlined,
                  label: priceLabel,
                  value: price,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _InfoTile(
                  icon: Icons.eco_outlined,
                  label: AppStrings.trOf(context, 'Category'),
                  value: category,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _InfoTile(
                  icon: Icons.scale_outlined,
                  label: AppStrings.trOf(context, 'Unit'),
                  value: unitLabel,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _InfoTile(
                  icon: Icons.location_on_outlined,
                  label: AppStrings.trOf(context, 'Pickup location'),
                  value: location,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _C.tile,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _C.tileIcon,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 18, color: _C.green),
          ),
          const SizedBox(height: 10),
          Text(label, style: _T.rowLabel),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _T.rowValue,
          ),
        ],
      ),
    );
  }
}

class _PerformanceBody extends StatelessWidget {
  const _PerformanceBody({required this.onShare});

  final Future<void> Function(BuildContext buttonContext) onShare;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Image(
          image: AssetImage('assets/product_details/illus.png'),
          height: 84,
        ),
        const SizedBox(height: 14),
        Text(
          AppStrings.trOf(context, 'Your first buyers are on their way'),
          textAlign: TextAlign.center,
          style: _T.headline,
        ),
        const SizedBox(height: 6),
        Text(
          AppStrings.trOf(
            context,
            'No views or orders yet. Share the listing to speed things up.',
          ),
          textAlign: TextAlign.center,
          style: _T.perfBody,
        ),
        const SizedBox(height: 16),
        Builder(
          builder: (buttonContext) => GestureDetector(
            key: const ValueKey('share-product'),
            behavior: HitTestBehavior.opaque,
            onTap: () => onShare(buttonContext),
            child: HoverPress.button(
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 28),
                decoration: BoxDecoration(
                  color: _C.lime,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.ios_share_rounded,
                      size: 18,
                      color: Color(0xFF0D3B25),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      AppStrings.trOf(context, 'Share'),
                      style: const TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0D3B25),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FulfilmentRow extends StatelessWidget {
  const _FulfilmentRow({
    required this.toggleKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isOn,
    required this.onTap,
  });

  final Key toggleKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool isOn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: _C.tileIcon,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, size: 21, color: _C.green),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.black,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 12,
                  color: Color(0xFF848484),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _Toggle(key: toggleKey, isOn: isOn, onTap: onTap),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.background,
    required this.border,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color border;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: HoverPress.button(
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({super.key, required this.isOn, required this.onTap});

  final bool isOn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: isOn,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: HoverPress.control(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            width: 50,
            height: 30,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: isOn ? _C.green : const Color(0xFFD5DCD6),
              borderRadius: BorderRadius.circular(15),
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              alignment: isOn ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 24,
                height: 24,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: Color(0x33000000), blurRadius: 3),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
