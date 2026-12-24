import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../data/api_error.dart';
import '../data/product_store.dart';
import '../data/seller_product_repository.dart';
import '../data/seller_profile_store.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation.dart';
import '../widgets/artboard.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/page_header.dart';
import 'my_orders_screen.dart';
import 'profile_screen.dart';
import 'report_problem_screen.dart';

import '../widgets/app_notice.dart';
export '../data/product_store.dart' show ProductPhoto;

typedef ProductPhotoPicker = Future<ProductPhoto?> Function();
typedef MultiProductPhotoPicker =
    Future<List<ProductPhoto>> Function(int remaining);

/// Saves a [ProductDraft] with its photos and returns the stored product.
/// Used by tests to intercept the save without touching the real store.
typedef ProductSaver = Future<Product> Function(
  ProductDraft draft,
  List<ProductPhoto> photos,
);

/// "Add Products" screen for farmers and grocery shop owners to list items.
///
/// Opened with [product] it becomes the **edit** form: the fields open
/// prefilled from that listing and saving updates it in place instead of
/// creating a new one.
class AddProductsScreen extends StatefulWidget {
  const AddProductsScreen({
    super.key,
    this.photoPicker,
    this.multiPhotoPicker,
    this.productSaver,
    this.product,
  });

  final ProductPhotoPicker? photoPicker;
  final MultiProductPhotoPicker? multiPhotoPicker;
  final ProductSaver? productSaver;

  /// The existing listing to edit. Null means the screen adds a new one.
  final Product? product;

  /// Fallbacks for tests that open this screen through [goToAddProduct],
  /// which builds it without injectable dependencies.
  @visibleForTesting
  static ProductPhotoPicker? debugPhotoPicker;

  @visibleForTesting
  static ProductSaver? debugProductSaver;

  static const int maxPhotos = 5;
  static const String tomatoAsset = 'assets/products/tomato.png';
  static const double designWidth = 412;

  /// Extended height so the Delivery Options card clears the pinned
  /// Continue button and [BottomNavBar] without leaving excess blank space.
  static const double designHeight = 1610;

  @override
  State<AddProductsScreen> createState() => _AddProductsScreenState();
}

class _AddProductsScreenState extends State<AddProductsScreen> {
  int _category = 0; // Default to 'Vegetables' so a chip is visibly selected
  int _status = 0;
  int _quantity = 50;
  String _selectedUnit = 'kg';

  final TextEditingController _name = TextEditingController();
  final TextEditingController _price = TextEditingController();
  final TextEditingController _description = TextEditingController();

  final FocusNode _nameFocus = FocusNode();
  final FocusNode _priceFocus = FocusNode();
  final FocusNode _descriptionFocus = FocusNode();

  final List<ProductPhoto> _photos = [];
  final List<String> _existingImageUrls = <String>[];
  int _currentPage = 0;
  bool _isPicking = false;
  bool _isPhotoAnimating = false;
  bool _isSaving = false;
  final PageController _photoController = PageController(viewportFraction: 0.6);

  int get _totalPhotoCount => _existingImageUrls.length + _photos.length;

  /// Delivery preference toggles for this product.
  bool _buyerPickup = false;
  bool _delivery = false;

  static const _categories = ['Vegetables', 'Fruits', 'Grains & pulses'];
  static const _units = ['kg', 'g', 'pc', 'dozen', 'bundle', 'L', 'ml'];

  @override
  void initState() {
    super.initState();
    // New products start with delivery options off; edit mode pre-fills below.

    // Edit mode opens with the existing listing's values. Applied before
    // the change listeners attach, so the prefill never fires setState
    // while this state is still being initialized.
    _prefillFromProduct(widget.product);

    // Rebuild progress indicator dynamically when text fields change
    _name.addListener(_onFormChanged);
    _price.addListener(_onFormChanged);
    _description.addListener(_onFormChanged);
  }

  /// Whether the screen updates an existing listing instead of adding one.
  bool get _isEditing => widget.product != null;

  /// Prefills the form from [product]; a no-op on the plain add screen.
  void _prefillFromProduct(Product? product) {
    if (product == null) return;
    _name.text = product.name;
    _price.text = product.price == product.price.roundToDouble()
        ? product.price.toStringAsFixed(0)
        : product.price.toStringAsFixed(2);
    _description.text = product.description;
    final int categoryIndex = _categories.indexOf(product.category);
    _category = categoryIndex >= 0 ? categoryIndex : 0;
    // The chips are ordered Active / Out of stock / Draft, which is exactly
    // the ProductStatus enum order.
    _status = product.status.index;
    _quantity = product.quantity;
    _selectedUnit = _units.contains(product.unit) ? product.unit : 'kg';
    _photos.addAll(product.photos);
    _existingImageUrls.addAll(
      product.imageUrls.where((String url) => url.trim().isNotEmpty),
    );
    _buyerPickup = product.buyerPickupEnabled;
    _delivery = product.deliveryEnabled;
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  /// Computes the active step number (1 to 5) and matching section label from
  /// the first incomplete section so the number and label always agree.
  ({int step, String label}) get _stepProgress {
    if (_totalPhotoCount == 0) {
      return (step: 1, label: 'Product Photos');
    }
    if (_name.text.trim().isEmpty || _category < 0) {
      return (step: 2, label: 'Basic Information');
    }
    final double? parsedPrice = double.tryParse(
      _price.text.replaceAll('\u20B9', '').replaceAll(',', '').trim(),
    );
    if (parsedPrice == null || parsedPrice <= 0 || _quantity <= 0) {
      return (step: 3, label: 'Pricing & Quantity');
    }
    if (_description.text.trim().isEmpty) {
      return (step: 4, label: 'Product Description');
    }
    return (step: 5, label: 'Ready to Publish');
  }

  int get _completedSteps => _stepProgress.step;

  String get _currentStepLabel => _stepProgress.label;

  int get _photoPageCount {
    if (_totalPhotoCount == 0) return 0;
    return _totalPhotoCount < AddProductsScreen.maxPhotos
        ? _totalPhotoCount + 1
        : _totalPhotoCount;
  }

  Future<void> _addPhoto() async {
    if (_isPicking || _isPhotoAnimating) return;
    if (_totalPhotoCount >= AddProductsScreen.maxPhotos) {
      AppNotice.show(context, AppStrings.trOf(context, 'You can add up to 5 photos.'));
      return;
    }

    // If a custom photoPicker / multiPhotoPicker is injected (e.g. in tests),
    // use it directly. Otherwise, let the seller choose Camera or Gallery.
    final ProductPhotoPicker? picker =
        widget.photoPicker ?? AddProductsScreen.debugPhotoPicker;
    final MultiProductPhotoPicker? multiPicker = widget.multiPhotoPicker;
    ImageSource? chosenSource;
    if (picker == null && multiPicker == null) {
      chosenSource = await _showImageSourceSheet();
      if (chosenSource == null || !mounted) return;
    }

    setState(() => _isPicking = true);

    final List<ProductPhoto> picked = <ProductPhoto>[];
    final int availableBeforePick = AddProductsScreen.maxPhotos - _totalPhotoCount;
    bool exceededLimit = false;
    try {
      if (multiPicker != null) {
        picked.addAll(await multiPicker(availableBeforePick));
      } else if (picker != null) {
        final photo = await picker();
        if (photo != null) picked.add(photo);
      } else {
        final ({List<ProductPhoto> photos, bool exceededLimit}) result =
            await _pickPhotos(chosenSource!);
        picked.addAll(result.photos);
        exceededLimit = result.exceededLimit;
      }
    } catch (_) {
      if (mounted) {
        AppNotice.show(context, AppStrings.trOf(context, 'Could not open the photo picker.'));
      }
    }

    if (!mounted) return;
    final int available = AddProductsScreen.maxPhotos - _totalPhotoCount;
    exceededLimit = exceededLimit || picked.length > available;
    final List<ProductPhoto> toAdd = picked.take(available).toList();
    final int target = _totalPhotoCount;
    setState(() {
      _isPicking = false;
      if (toAdd.isNotEmpty) {
        _photos.addAll(toAdd);
        _currentPage = target;
      }
    });
    if (exceededLimit) {
      AppNotice.show(
        context,
        AppStrings.trOf(context, 'You can add up to 5 photos.'),
      );
    }
    if (toAdd.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_photoController.hasClients) return;
        if (_photoController.page?.round() == target) return;
        _animateToPage(target);
      });
    }
  }

  Future<ImageSource?> _showImageSourceSheet() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: AppColors.cardWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.trOf(context, 'Add Product Photo'),
                style: AppTextStyles.sectionHeader,
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const _SectionIcon(icon: Icons.photo_library_outlined),
                title: Text(AppStrings.trOf(context, 'Choose from Gallery')),
                onTap: () => Navigator.of(context).pop(ImageSource.gallery),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const _SectionIcon(icon: Icons.camera_alt_outlined),
                title: Text(AppStrings.trOf(context, 'Take a Photo')),
                onTap: () => Navigator.of(context).pop(ImageSource.camera),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<ProductPhoto?> _pickPhoto(ImageSource source) async {
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (file == null) return null;
    return ProductPhoto(bytes: await file.readAsBytes());
  }

  Future<({List<ProductPhoto> photos, bool exceededLimit})> _pickPhotos(
    ImageSource source,
  ) async {
    if (source == ImageSource.gallery) {
      final int remaining = AddProductsScreen.maxPhotos - _totalPhotoCount;
      if (remaining <= 0) {
        return (photos: const <ProductPhoto>[], exceededLimit: true);
      }
      // Android/iOS multi-image pickers reject `limit < 2`, so use the single
      // picker when only 1 slot remains and pass `limit: remaining` otherwise.
      if (remaining == 1) {
        final ProductPhoto? photo = await _pickPhoto(ImageSource.gallery);
        return (
          photos: photo == null
              ? const <ProductPhoto>[]
              : <ProductPhoto>[photo],
          exceededLimit: false,
        );
      }
      final List<XFile> files = await ImagePicker().pickMultiImage(
        maxWidth: 1600,
        imageQuality: 85,
        limit: remaining,
      );
      if (files.isEmpty) {
        return (photos: const <ProductPhoto>[], exceededLimit: false);
      }
      final bool exceeded = files.length > remaining;
      final List<XFile> selected = files.take(remaining).toList();
      final List<ProductPhoto> photos = <ProductPhoto>[];
      for (final XFile file in selected) {
        photos.add(ProductPhoto(bytes: await file.readAsBytes()));
      }
      return (photos: photos, exceededLimit: exceeded);
    }

    final photo = await _pickPhoto(source);
    return (
      photos: photo == null ? const <ProductPhoto>[] : <ProductPhoto>[photo],
      exceededLimit: false,
    );
  }

  Future<void> _animateToPage(int target) async {
    if (_isPhotoAnimating || !_photoController.hasClients) return;
    _isPhotoAnimating = true;
    try {
      await _photoController.animateToPage(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    } finally {
      _isPhotoAnimating = false;
    }
  }

  void _removeCurrentPhoto() {
    if (_totalPhotoCount == 0 ||
        _currentPage >= _totalPhotoCount ||
        _isPhotoAnimating ||
        (_photoController.hasClients &&
            _photoController.position.isScrollingNotifier.value)) {
      return;
    }
    setState(() {
      if (_currentPage < _existingImageUrls.length) {
        _existingImageUrls.removeAt(_currentPage);
      } else {
        _photos.removeAt(_currentPage - _existingImageUrls.length);
      }
      final pageCount = _photoPageCount;
      if (pageCount == 0) {
        _currentPage = 0;
      } else if (_currentPage >= pageCount) {
        _currentPage = pageCount - 1;
      }
    });
    if (_totalPhotoCount == 0) return;
    final target = _currentPage;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_photoController.hasClients) return;
      _photoController.jumpToPage(target);
    });
  }

  void _reorderPhotos(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;
    if (oldIndex < 0 || oldIndex >= _totalPhotoCount) return;
    if (newIndex < 0 || newIndex >= _totalPhotoCount) return;
    if (oldIndex == newIndex) return;
    setState(() {
      final List<Object> combined = <Object>[
        ..._existingImageUrls,
        ..._photos,
      ];
      final Object item = combined.removeAt(oldIndex);
      combined.insert(newIndex, item);
      _existingImageUrls
        ..clear()
        ..addAll(combined.whereType<String>());
      _photos
        ..clear()
        ..addAll(combined.whereType<ProductPhoto>());
      _currentPage = newIndex;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_photoController.hasClients) return;
      _photoController.jumpToPage(newIndex);
    });
  }

  void _showPhoto(int offset) {
    if (_totalPhotoCount == 0 || _isPhotoAnimating) return;
    final pageCount = _photoPageCount;
    if (pageCount <= 1) return;
    if (_photoController.hasClients &&
        _photoController.position.isScrollingNotifier.value) {
      return;
    }
    final target = (_currentPage + offset + pageCount) % pageCount;
    if (target == _currentPage) return;
    setState(() => _currentPage = target);
    if (!_photoController.hasClients) return;
    _animateToPage(target);
  }

  void _previewPhoto(int index) {
    if (index < 0 || index >= _totalPhotoCount) return;
    final bool isExisting = index < _existingImageUrls.length;
    showDialog<void>(
      context: context,
      barrierColor: const Color(0xA6000000),
      builder: (context) => _PhotoPreviewDialog(
        photo: isExisting ? null : _photos[index - _existingImageUrls.length],
        imageUrl: isExisting ? _existingImageUrls[index] : null,
      ),
    );
  }

  Future<void> _editQuantityDialog() async {
    final int? result = await showDialog<int>(
      context: context,
      builder: (dialogContext) =>
          _QuantityDialog(initialQuantity: _quantity, unit: _selectedUnit),
    );
    if (result != null && result >= 0 && mounted) {
      setState(() => _quantity = result);
    }
  }

  /// The edit-mode result: the product being edited with every field the
  /// form owns replaced by the current form values.
  Product _editedProduct(ProductDraft draft) {
    final Product product = widget.product!;
    return product.copyWith(
      name: draft.name,
      category: draft.category,
      price: draft.price,
      unit: draft.unit,
      quantity: draft.quantity,
      description: draft.description,
      status: draft.status,
      photos: List<ProductPhoto>.unmodifiable(_photos),
      imageUrls: List<String>.unmodifiable(_existingImageUrls),
      buyerPickupEnabled: draft.buyerPickupEnabled,
      deliveryEnabled: draft.deliveryEnabled,
    );
  }

  Future<void> _saveProduct() async {
    if (_isSaving) return;
    if (_totalPhotoCount == 0) {
      AppNotice.show(
        context,
        AppStrings.trOf(context, 'Please add at least one product photo.'),
        type: AppNoticeType.error,
      );
      return;
    }
    final String name = _name.text.trim();
    if (name.isEmpty) {
      _nameFocus.requestFocus();
      AppNotice.show(context, AppStrings.trOf(context, 'Please enter a product name.'));
      return;
    }
    if (_category < 0 || _category >= _categories.length) {
      AppNotice.show(context, AppStrings.trOf(context, 'Please select a product category.'));
      return;
    }
    final String rawPrice = _price.text
        .replaceAll('\u20B9', '')
        .replaceAll(',', '')
        .trim();
    final double? price = double.tryParse(rawPrice);
    if (price == null || !price.isFinite || price <= 0) {
      _priceFocus.requestFocus();
      AppNotice.show(context, AppStrings.trOf(
              context,
              'Please enter a valid price greater than 0.',
            ));
      return;
    }
    if (_quantity <= 0 && _status == 0) {
      AppNotice.show(context, AppStrings.trOf(
              context,
              'Quantity must be greater than 0 for Active products.',
            ));
      return;
    }
    if (_status == 0 && !_buyerPickup && !_delivery) {
      AppNotice.show(
        context,
        AppStrings.trOf(context, 'Please enable at least one delivery method.'),
        type: AppNoticeType.error,
      );
      return;
    }

    setState(() => _isSaving = true);
    FocusScope.of(context).unfocus();

    final ProductDraft draft = ProductDraft(
      name: name,
      category: _categories[_category],
      price: price,
      unit: _selectedUnit,
      quantity: _quantity,
      description: _description.text.trim(),
      status: ProductStatus.values[_status],
      buyerPickupEnabled: _buyerPickup,
      deliveryEnabled: _delivery,
    );

    try {
      final ProductSaver? saver =
          widget.productSaver ?? AddProductsScreen.debugProductSaver;
      Product? saved;
      if (saver != null) {
        await saver(draft, _photos);
      } else if (_isEditing) {
        // Update the existing listing in place: copyWith keeps the id, the
        // owner and any image urls the product already had.
        saved = await SellerProductRepository().updateProduct(
          _editedProduct(draft),
        );
      } else {
        // Photos upload to Cloudinary (via the product-image Edge Function)
        // and the row goes to the `sellers_products` table, keyed by this
        // seller's Firebase UID — that is what makes the listing reappear on
        // any other device.
        // When the backend is unreachable the repository keeps the product
        // on the device instead, which `saved.isLocal` reports below.
        saved = await SellerProductRepository().addProduct(
          draft,
          _photos,
          userId: ProductStore.instance.userId,
        );
      }
      if (!mounted) return;
      if (!mounted) return;
      final bool deviceOnly = saved?.isLocal ?? false;
      AppNotice.show(
        context,
        deviceOnly
            ? AppStrings.trOf(
                context,
                'Saved on this device only - not yet synced to your '
                'Supabase account. Check your connection and add '
                'it again.',
              )
            : AppStrings.trOf(
                context,
                _isEditing
                    ? 'Product updated successfully!'
                    : 'Product added successfully!',
              ),
        type: deviceOnly ? AppNoticeType.error : AppNoticeType.success,
      );
      Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        final String message = e is ApiException
            ? e.message
            : 'Failed to save product. Please try again.';
        AppNotice.show(context, message);
      }
    }
  }

  @override
  void dispose() {
    _name.removeListener(_onFormChanged);
    _price.removeListener(_onFormChanged);
    _description.removeListener(_onFormChanged);
    _photoController.dispose();
    _name.dispose();
    _price.dispose();
    _description.dispose();
    _nameFocus.dispose();
    _priceFocus.dispose();
    _descriptionFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isKeyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return PopScope(
      canPop: !_isSaving,
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.translucent,
        child: Scaffold(
        backgroundColor: AppColors.dashboardBg,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale =
                  (constraints.maxWidth / AddProductsScreen.designWidth)
                      .clamp(0.0, Artboard.defaultMaxScale)
                      .toDouble();
              final String langCode = Localizations.localeOf(context)
                  .languageCode;
              final bool isTa = langCode == 'ta';
              final bool isMl = langCode == 'ml' || langCode == 'si';
              final double taShift = isTa ? 30.0 : 0.0;
              final double mlShift = isMl ? 44.0 : 0.0;
              final double categoryWrapExtra = isTa ? 96.0 : (isMl ? 56.0 : 0.0);
              final double siExtra = langCode == 'si' ? 46.0 : 0.0;
              return Column(
                children: [
                  Expanded(
                    child: Artboard(
                      designWidth: AddProductsScreen.designWidth,
                      designHeight:
                          AddProductsScreen.designHeight +
                          taShift * 2 +
                          (isTa ? 24 : 0) +
                          (isTa ? 72 : 0) +
                          mlShift +
                          (isMl ? 24 : 0) +
                          (isMl ? 72 : 0) +
                          categoryWrapExtra +
                          siExtra +
                          160,
                         
                      scrollable: true,
                      child: Stack(
                        children: [
                          Positioned(
                            left: 0,
                            top: 24,
                            child: PageHeader(
                              title: _isEditing
                                  ? AppStrings.trOf(context, 'Edit Product')
                                  : AppStrings.trOf(context, 'Add Products'),
                            ),
                          ),
                          if (!_isEditing)
                            Positioned(
                              right: 24,
                              top: 24,
                              child: Semantics(
                                button: true,
                                label: AppStrings.trOf(
                                  context,
                                  'Report a problem',
                                ),
                                child: GestureDetector(
                                  key: const Key('add-products-report'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const ReportProblemScreen(),
                                      ),
                                    );
                                  },
                                  child: Container(
                                    width: 36,
                                    height: 36,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: AppColors.listIconTile,
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: const Icon(
                                      Icons.flag_outlined,
                                      size: 18,
                                      color: AppColors.listIconInk,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            left: 24,
                            top: 76,
                            child: _ProgressCard(
                              step: _completedSteps,
                              label: _currentStepLabel,
                            ),
                          ),
                          // 1. Product photos card.
                          Positioned(
                            left: 24,
                            top: 148,
                            child: _PhotosCard(
                              photos: _photos,
                              existingImageUrls: _existingImageUrls,
                              controller: _photoController,
                              currentPage: _currentPage,
                              isPicking: _isPicking,
                              onAdd: _addPhoto,
                              onRemove: _removeCurrentPhoto,
                              onPreview: _previewPhoto,
                              onNext: () => _showPhoto(1),
                              onPrevious: () => _showPhoto(-1),
                              onPageChanged: (index) {
                                if (_currentPage != index) {
                                  setState(() => _currentPage = index);
                                }
                              },
                              onReorder: _reorderPhotos,
                            ),
                          ),
                          // 2. Basic information card.
                          Positioned(
                            left: 24,
                            top: 428 + taShift + mlShift + (_totalPhotoCount > 0 ? 58.0 : 0.0),
                            child: SizedBox(
                              width: 364,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Stack(
                                    children: [
                                      const Positioned.fill(
                                        child: _CardBackground(),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                const _SectionIcon(icon: Icons.subject),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      const SizedBox(height: 4),
                                                      Text(
                                                        AppStrings.trOf(
                                                          context,
                                                          'Basic Information',
                                                        ),
                                                        style: AppTextStyles.sectionHeader,
                                                      ),
                                                      const SizedBox(height: 4),
                                                      Text(
                                                        AppStrings.trOf(
                                                          context,
                                                          'Tell us about your product',
                                                        ),
                                                        style: AppTextStyles.dashboardSubtitle
                                                            .copyWith(height: 1.3),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            SizedBox(height: 18 + taShift),
                                            Text(
                                              AppStrings.trOf(context, 'Product Name'),
                                              style: AppTextStyles.fieldLabelSoft,
                                            ),
                                            const SizedBox(height: 6),
                                            _InputField(
                                              icon: Icons.sell_outlined,
                                              hint: AppStrings.trOf(
                                                context,
                                                'e.g. Fresh Tomatoes',
                                              ),
                                              controller: _name,
                                              focusNode: _nameFocus,
                                              textInputAction: TextInputAction.next,
                                              onSubmitted: (_) =>
                                                  _priceFocus.requestFocus(),
                                              fieldKey: const ValueKey('product-name'),
                                            ),
                                            SizedBox(height: 16 + taShift),
                                            Text(
                                              AppStrings.trOf(context, 'Category'),
                                              style: AppTextStyles.fieldLabelSoft,
                                            ),
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: [
                                                for (
                                                  var i = 0;
                                                  i < _categories.length;
                                                  i++
                                                )
                                                  _Chip(
                                                    label: AppStrings.trOf(
                                                      context,
                                                      _categories[i],
                                                    ),
                                                    selected: _category == i,
                                                    onTap: () =>
                                                        setState(() => _category = i),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                                   // 3. Pricing & quantity card.
                                  SizedBox(
                                    width: 364,
                                    height: langCode == 'si' ? 290 : 244,
                                    child: Stack(
                                      children: [
                                        const Positioned.fill(
                                          child: _CardBackground(),
                                        ),
                                        const Positioned(
                                          left: 16,
                                          top: 20,
                                          child: _SectionIcon(
                                            icon: Icons.currency_rupee,
                                          ),
                                        ),
                                        Positioned(
                                          left: 72,
                                          right: 16,
                                          top: 24,
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              AppStrings.trOf(
                                                context,
                                                'Pricing & Quantity',
                                              ),
                                              maxLines: 1,
                                              softWrap: false,
                                              style: AppTextStyles.sectionHeader,
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          left: 72,
                                          top: 50,
                                          right: 16,
                                          child: Text(
                                            AppStrings.trOf(
                                              context,
                                              'Set your price and available quantity',
                                            ),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyles.dashboardSubtitle
                                                .copyWith(height: 1.3),
                                          ),
                                        ),
                                        Positioned(
                                          left: 16,
                                          top: 90 + (langCode == 'si' ? 20 : 0),
                                          child: Text(
                                            AppStrings.trOf(
                                              context,
                                              'Price per unit',
                                            ),
                                            style: AppTextStyles.fieldLabelSoft,
                                          ),
                                        ),
                                        Positioned(
                                          right: 13,
                                          top: 92 + (langCode == 'si' ? 20 : 0),
                                          width: 83,
                                          child: Center(
                                            child: () {
                                              final bool isSi = langCode == 'si';
                                              final text = Text(
                                                AppStrings.trOf(context, 'Unit'),
                                                style: AppTextStyles.fieldLabelSoft,
                                                textAlign: TextAlign.center,
                                                maxLines: 1,
                                                overflow: isSi
                                                    ? TextOverflow.visible
                                                    : TextOverflow.ellipsis,
                                                softWrap: false,
                                              );
                                              return isSi
                                                  ? FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: text,
                                                    )
                                                  : text;
                                            }(),
                                          ),
                                        ),
                                        Positioned(
                                          left: 16,
                                          top: 114 + (langCode == 'si' ? 20 : 0),
                                          child: _InputField(
                                            icon: Icons.currency_rupee,
                                            hint: AppStrings.trOf(context, 'e.g. 48'),
                                            width: 242,
                                            controller: _price,
                                            focusNode: _priceFocus,
                                            keyboardType:
                                                const TextInputType.numberWithOptions(
                                                  decimal: true,
                                                ),
                                            inputFormatters: [
                                              FilteringTextInputFormatter.allow(
                                                RegExp(r'^\d*\.?\d{0,2}'),
                                              ),
                                            ],
                                            textInputAction: TextInputAction.next,
                                            onSubmitted: (_) =>
                                                _descriptionFocus.requestFocus(),
                                            fieldKey: const ValueKey('product-price'),
                                          ),
                                        ),
                                        Positioned(
                                          right: 13,
                                          top: 114 + (langCode == 'si' ? 20 : 0),
                                          child: _UnitSelector(
                                            selectedUnit: _selectedUnit,
                                            units: _units,
                                            onSelected: (unit) {
                                              setState(() => _selectedUnit = unit);
                                            },
                                          ),
                                        ),
                                        Positioned(
                                          left: 16,
                                          top: 174 + (langCode == 'si' ? 20 : 0),
                                          child: Text(
                                            AppStrings.trOf(
                                              context,
                                              'Available Quantity',
                                            ),
                                            style: AppTextStyles.fieldLabelSoft,
                                          ),
                                        ),
                                        Positioned(
                                          left: 16,
                                          top: 195 + (langCode == 'si' ? 20 : 0),
                                          child: _QtyStepper(
                                            quantity: _quantity,
                                            unit: _selectedUnit,
                                            onTapValue: _editQuantityDialog,
                                            onDecrement: () => setState(() {
                                              if (_quantity > 0) _quantity--;
                                            }),
                                            onIncrement: () =>
                                                setState(() => _quantity++),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // 4. Description card.
                          Positioned(
                            left: 24,
                            top: 976 + taShift * 2 + 24 + categoryWrapExtra + siExtra,
                            child: SizedBox(
                              width: 364,
                              height: 234 + (isTa ? 24 : 0) + (isMl ? 24 : 0),
                              child: Stack(
                                children: [
                                  const Positioned.fill(
                                    child: _CardBackground(),
                                  ),
                                  const Positioned(
                                    left: 16,
                                    top: 20,
                                    child: _SectionIcon(
                                      icon: Icons.description_outlined,
                                    ),
                                  ),
                                  Positioned(
                                    left: 72,
                                    right: 16,
                                    top: 24,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        AppStrings.trOf(
                                          context,
                                          'Product Description',
                                        ),
                                        maxLines: 1,
                                        softWrap: false,
                                        style: AppTextStyles.sectionHeader,
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 72,
                                    top: 50,
                                    right: 16,
                                    child: Text(
                                      AppStrings.trOf(
                                        context,
                                        'Help buyers know more about your product.',
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.dashboardSubtitle
                                          .copyWith(height: 1.3),
                                    ),
                                  ),
                                  Positioned(
                                    left: 16,
                                    top: 96 + ((isTa || isMl) ? 24 : 0),
                                    child: Container(
                                      width: 332,
                                      height: 98,
                                      padding: const EdgeInsets.fromLTRB(
                                        14,
                                        12,
                                        14,
                                        12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.fieldFillSoft,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: AppColors.fieldBorderSoft,
                                        ),
                                      ),
                                      child: TextField(
                                        key: const ValueKey(
                                          'product-description',
                                        ),
                                        controller: _description,
                                        focusNode: _descriptionFocus,
                                        maxLines: null,
                                        expands: true,
                                        maxLength: 500,
                                        // Ensures the field scrolls well above the soft keyboard
                                        scrollPadding: const EdgeInsets.only(
                                          bottom: 220,
                                        ),
                                        buildCounter: (
                                          context, {
                                          required currentLength,
                                          required isFocused,
                                          required maxLength,
                                        }) => null,
                                        style: AppTextStyles.inputInkSoft,
                                        cursorColor: AppColors.inputCaret,
                                        decoration: InputDecoration(
                                          isDense: true,
                                          border: InputBorder.none,
                                          contentPadding: EdgeInsets.zero,
                                          hintText: AppStrings.trOf(
                                            context,
                                            'Add details about freshness and origin...',
                                          ),
                                          hintStyle:
                                              AppTextStyles.inputHintSoft,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    right: 16,
                                    top: 202 + ((isTa || isMl) ? 24 : 0),
                                    child:
                                        ValueListenableBuilder<
                                          TextEditingValue
                                        >(
                                          valueListenable: _description,
                                          builder: (context, value, _) => Text(
                                            '${value.text.length}/500',
                                            style: AppTextStyles.descCounter,
                                          ),
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // 5. Status card (Fixed vertical overlap: starts at 1144 instead of 1122).
                          Positioned(
                            left: 24,
                            top:
                                1224 +
                                taShift * 2 +
                                24 +
                                (isTa ? 24 : 0) +
                                mlShift +
                                (isMl ? 24 : 0) +
                                categoryWrapExtra +
                                siExtra,
                            child: SizedBox(
                              width: 364,
                              height: 136 + (isTa ? 72 : 0) + (isMl ? 72 : 0),
                              child: Stack(
                                children: [
                                  const Positioned.fill(
                                    child: _CardBackground(),
                                  ),
                                  const Positioned(
                                    left: 16,
                                    top: 20,
                                    child: _SectionIcon(
                                      icon: Icons.visibility_outlined,
                                    ),
                                  ),
                                  Positioned(
                                    left: 72,
                                    right: 16,
                                    top: 24,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        AppStrings.trOf(
                                          context,
                                          'Product Status',
                                        ),
                                        maxLines: 1,
                                        softWrap: false,
                                        style: AppTextStyles.sectionHeader,
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 72,
                                    top: 50,
                                    right: 16,
                                    child: Text(
                                      AppStrings.trOf(
                                        context,
                                        'Control whether buyers can see this product.',
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.dashboardSubtitle
                                          .copyWith(height: 1.3),
                                    ),
                                  ),
                                  Positioned(
                                    left: 16,
                                    right: 16,
                                    top: 100 + ((isTa || isMl) ? 24 : 0),
                                    child: (isTa || isMl)
                                        ? Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            children: [
                                              _StatusChip(
                                                label: AppStrings.trOf(
                                                  context,
                                                  'Active',
                                                ),
                                                dotColor:
                                                    AppColors.progressFillSoft,
                                                selected: _status == 0,
                                                onTap: () =>
                                                    setState(() => _status = 0),
                                              ),
                                              _StatusChip(
                                                label: AppStrings.trOf(
                                                  context,
                                                  'Out of stock',
                                                ),
                                                dotColor:
                                                    AppColors.statusOutOfDot,
                                                selected: _status == 1,
                                                onTap: () =>
                                                    setState(() => _status = 1),
                                              ),
                                              _StatusChip(
                                                label: AppStrings.trOf(
                                                  context,
                                                  'Draft',
                                                ),
                                                dotColor:
                                                    AppColors.darkGreenInk,
                                                selected: _status == 2,
                                                onTap: () =>
                                                    setState(() => _status = 2),
                                              ),
                                            ],
                                          )
                                        : SizedBox(
                                            width: 332,
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerLeft,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  _StatusChip(
                                                    label: AppStrings.trOf(
                                                      context,
                                                      'Active',
                                                    ),
                                                    dotColor: AppColors
                                                        .progressFillSoft,
                                                    selected: _status == 0,
                                                    onTap: () => setState(
                                                      () => _status = 0,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  _StatusChip(
                                                    label: AppStrings.trOf(
                                                      context,
                                                      'Out of stock',
                                                    ),
                                                    dotColor: AppColors
                                                        .statusOutOfDot,
                                                    selected: _status == 1,
                                                    onTap: () => setState(
                                                      () => _status = 1,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  _StatusChip(
                                                    label: AppStrings.trOf(
                                                      context,
                                                      'Draft',
                                                    ),
                                                    dotColor:
                                                        AppColors.darkGreenInk,
                                                    selected: _status == 2,
                                                    onTap: () => setState(
                                                      () => _status = 2,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Delivery Options card.
                          Positioned(
                            left: 24,
                            top:
                                1376 +
                                taShift * 2 +
                                24 +
                                (isTa ? 24 : 0) +
                                (isTa ? 72 : 0) +
                                mlShift +
                                (isMl ? 24 : 0) +
                                (isMl ? 72 : 0) +
                                categoryWrapExtra +
                                 siExtra,
                            child: SizedBox(
                              width: 364,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppColors.cardWhite,
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x0F000000),
                                      blurRadius: 10,
                                      offset: Offset(0, 4),
                                    ),
                                  ],
                                ),
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  20,
                                  16,
                                  20,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const _SectionIcon(
                                          icon: Icons.shopping_cart,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                AppStrings.trOf(
                                                  context,
                                                  'How buyers get orders',
                                                ),
                                                style:
                                                    AppTextStyles.sectionHeader,
                                                softWrap: true,
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                AppStrings.trOf(
                                                  context,
                                                  'Choose how you want to sell.',
                                                ),
                                                style: AppTextStyles
                                                    .dashboardSubtitle
                                                    .copyWith(height: 1.3),
                                                softWrap: true,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    _DeliveryToggle(
                                      title: AppStrings.trOf(
                                        context,
                                        'Buyer Pickup',
                                      ),
                                      subtitle: AppStrings.trOf(
                                        context,
                                        'Buyers collect from your location',
                                      ),
                                      value: _buyerPickup,
                                      onChanged: (value) {
                                        setState(() => _buyerPickup = value);
                                        SellerProfileStore.instance
                                            .setDeliveryOptions(
                                              buyerPickup: value,
                                              delivery: _delivery,
                                            );
                                      },
                                    ),
                                    const SizedBox(height: 12),
                                    _DeliveryToggle(
                                      title: AppStrings.trOf(
                                        context,
                                        'Delivery',
                                      ),
                                      subtitle: AppStrings.trOf(
                                        context,
                                        'You deliver to the buyer',
                                      ),
                                      value: _delivery,
                                      onChanged: (value) {
                                        setState(() => _delivery = value);
                                        SellerProfileStore.instance
                                            .setDeliveryOptions(
                                              buyerPickup: _buyerPickup,
                                              delivery: value,
                                            );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Continue/Save footer sits below the scrollable form and
                  // clears the raised center "+" FAB on the bottom nav bar.
                  Container(
                    color: AppColors.dashboardBg,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      10,
                      16,
                      isKeyboardOpen ? 12 : (22 * scale) + 12,
                    ),
                    child: SafeArea(
                      top: false,
                      bottom: isKeyboardOpen,
                      child: SizedBox(
                        height: 54,
                        child: _ContinueButton(
                          onTap: _saveProduct,
                          isLoading: _isSaving,
                          loadingLabel: _photos.isNotEmpty
                              ? AppStrings.trOf(context, 'Uploading photos...')
                              : AppStrings.trOf(context, 'Saving...'),
                          label: _isEditing
                              ? AppStrings.trOf(context, 'Save')
                              : AppStrings.trOf(context, 'Continue'),
                        ),
                      ),
                    ),
                  ),
                  // Hide the pinned BottomNavBar when the keyboard is open so
                  // it never blocks the active TextField or reduces typing area.
                  if (!isKeyboardOpen)
                    SizedBox(
                      width: BottomNavBar.designWidth * scale,
                      height: BottomNavBar.defaultBarHeight * scale,
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: SizedBox(
                          width: BottomNavBar.designWidth,
                          height: BottomNavBar.defaultBarHeight,
                          child: BottomNavBar(
                            selectedIndex: null,
                            onHomeTap: () => goToHome(context),
                            onProductsTap: () => goToProducts(context),
                            onAddTap: () {},
                            onOrdersTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const MyOrdersScreen(),
                              ),
                            ),
                            onProfileTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const ProfileScreen(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
    );
  }
}

class _UnitSelector extends StatelessWidget {
  const _UnitSelector({
    required this.selectedUnit,
    required this.units,
    required this.onSelected,
  });

  final String selectedUnit;
  final List<String> units;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: const ValueKey('product-unit-selector'),
      initialValue: selectedUnit,
      onSelected: onSelected,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: AppColors.cardWhite,
      itemBuilder: (context) => [
        for (final unit in units)
          PopupMenuItem<String>(
            value: unit,
            child: Text(
              unit,
              style: AppTextStyles.inputInkSoft.copyWith(
                fontWeight: unit == selectedUnit
                    ? FontWeight.w700
                    : FontWeight.w400,
              ),
            ),
          ),
      ],
      child: Container(
        width: 83,
        height: 41,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: AppColors.darkGreenInk,
          borderRadius: BorderRadius.circular(12),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(selectedUnit, style: AppTextStyles.chipActiveLabel),
              const SizedBox(width: 4),
              const Icon(
                Icons.keyboard_arrow_down,
                size: 14,
                color: AppColors.chipActiveText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeliveryToggle extends StatelessWidget {
  const _DeliveryToggle({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.black,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    softWrap: true,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Switch(
              value: value,
              activeThumbColor: AppColors.darkGreenInk,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _ContinueButton extends StatelessWidget {
  const _ContinueButton({
    required this.onTap,
    required this.label,
    this.isLoading = false,
    this.loadingLabel = 'Saving...',
  });

  final VoidCallback onTap;

  /// "Continue" while adding, "Save" while editing an existing listing.
  final String label;
  final bool isLoading;
  final String loadingLabel;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('add-product-continue'),
      onTap: isLoading ? null : onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: isLoading ? 0.85 : 1.0,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [
                AppColors.continueGradientStart,
                AppColors.continueGradientEnd,
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [
              BoxShadow(
                color: AppColors.continueGlow,
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: isLoading
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      key: ValueKey('add-product-continue-spinner'),
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(loadingLabel, style: AppTextStyles.button),
                  ],
                )
              : Text(label, style: AppTextStyles.button),
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.step, required this.label});

  final int step;
  final String label;

  @override
  Widget build(BuildContext context) {
    final double factor = (step / 5.0).clamp(0.2, 1.0);
    return Container(
      width: 364,
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 6,
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: ColoredBox(color: AppColors.progressTrackSoft),
                  ),
                  AnimatedFractionallySizedBox(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                    widthFactor: factor,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppColors.progressFillStart,
                            AppColors.progressFillEnd,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Scales the step caption down instead of overflowing when the
          // label renders wider than the card (e.g. the test font).
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppStrings.trOf(
                    context,
                    'Step {step} of {total}',
                  ).replaceAll('{step}', '$step').replaceAll('{total}', '5'),
                  style: AppTextStyles.stepSoftStrong,
                ),
                const SizedBox(width: 4),
                Text(
                  '- ${AppStrings.trOf(context, label)}',
                  style: AppTextStyles.stepSoftLabel,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotosCard extends StatelessWidget {
  const _PhotosCard({
    required this.photos,
    required this.existingImageUrls,
    required this.controller,
    required this.currentPage,
    required this.isPicking,
    required this.onAdd,
    required this.onRemove,
    required this.onPreview,
    required this.onNext,
    required this.onPrevious,
    required this.onPageChanged,
    required this.onReorder,
  });

  final List<ProductPhoto> photos;
  final List<String> existingImageUrls;
  final PageController controller;
  final int currentPage;
  final bool isPicking;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  final ValueChanged<int> onPreview;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final ValueChanged<int> onPageChanged;
  final void Function(int oldIndex, int newIndex) onReorder;

  @override
  Widget build(BuildContext context) {
    final String lang = Localizations.localeOf(context).languageCode;
    final bool isTa = lang == 'ta';
    final bool useTallHeader = isTa || lang == 'ml' || lang == 'si';
    final int total = existingImageUrls.length + photos.length;
    final hasPhotos = total > 0;
    final pageCount = total < AddProductsScreen.maxPhotos
        ? total + 1
        : total;
    final activeDot = currentPage < AddProductsScreen.maxPhotos
        ? currentPage
        : AddProductsScreen.maxPhotos - 1;
    final double taExtra = useTallHeader ? 30.0 : 0.0;
    final double reorderExtra = hasPhotos ? 58.0 : 0.0;
    return Container(
      width: 364,
      height: 264 + taExtra + reorderExtra,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 16,
            top: 20,
            child: _SectionIcon(icon: Icons.photo_library_outlined),
          ),
          if (useTallHeader)
            Positioned(
              left: 72,
              right: 16,
              top: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          AppStrings.trOf(context, 'Product Photos'),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF151515),
                            height: 1.2,
                          ),
                          softWrap: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        key: const ValueKey('photo-counter'),
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.photoBadge,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${photos.length}/${AddProductsScreen.maxPhotos}',
                          style: AppTextStyles.photoBadge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    AppStrings.trOf(
                      context,
                      'Add clear photos of your product',
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.dashboardSubtitle.copyWith(
                      height: 1.3,
                    ),
                    softWrap: true,
                  ),
                ],
              ),
            )
          else ...[
            Positioned(
              left: 72,
              right: 84,
              top: 20,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  AppStrings.trOf(context, 'Product Photos'),
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF151515),
                    height: 1.2,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 72,
              right: 16,
              top: 52,
              child: Text(
                AppStrings.trOf(context, 'Add clear photos of your product'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.dashboardSubtitle.copyWith(height: 1.3),
              ),
            ),
            Positioned(
              right: 16,
              top: 20,
              child: Container(
                key: const ValueKey('photo-counter'),
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.photoBadge,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${photos.length}/${AddProductsScreen.maxPhotos}',
                  style: AppTextStyles.photoBadge,
                ),
              ),
            ),
          ],
          Positioned(
            left: 0,
            top: 92 + taExtra,
            child: SizedBox(
              width: 364,
              height: 127,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (!hasPhotos) ...[
                    Positioned(
                      left: 0,
                      top: 0,
                      width: 364,
                      height: 132,
                      child: ClipRect(
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              left: -42,
                              top: 12,
                              child: Transform.rotate(
                                angle: -0.1419,
                                alignment: Alignment.topRight,
                                child: Container(
                                  width: 100,
                                  height: 114,
                                  decoration: const BoxDecoration(
                                    color: AppColors.addPhotoBg,
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(16),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 306,
                              top: 6,
                              child: Transform.rotate(
                                angle: 0.1419,
                                alignment: Alignment.topLeft,
                                child: Container(
                                  width: 100,
                                  height: 114,
                                  decoration: const BoxDecoration(
                                    color: AppColors.addPhotoBg,
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(16),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 88,
                      top: 0,
                      child: _AddPhotoTile(onTap: onAdd),
                    ),
                  ] else ...[
                    Positioned.fill(
                      child: PageView.builder(
                        key: const ValueKey('photo-carousel'),
                        controller: controller,
                        itemCount: pageCount,
                        onPageChanged: onPageChanged,
                        itemBuilder: (context, index) {
                          final int total = existingImageUrls.length + photos.length;
                          if (index == total) {
                            return Center(child: _AddPhotoTile(onTap: onAdd));
                          }
                          final bool isExisting = index < existingImageUrls.length;
                          final Widget image = isExisting
                              ? Image.network(
                                  existingImageUrls[index],
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Container(
                                    color: const Color(0xFFE6EFE1),
                                    alignment: Alignment.center,
                                    child: const Icon(
                                      Icons.image_not_supported_outlined,
                                      color: Color(0xFF6E8C5D),
                                    ),
                                  ),
                                )
                              : Image.memory(
                                  photos[index - existingImageUrls.length].bytes,
                                  fit: BoxFit.cover,
                                );
                          return Center(
                            child: SizedBox(
                              key: ValueKey('product-photo-$index'),
                              width: 188,
                              height: 127,
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: GestureDetector(
                                      onTap: () => onPreview(index),
                                      behavior: HitTestBehavior.opaque,
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(16),
                                        child: image,
                                      ),
                                    ),
                                  ),
                                  if (index == currentPage)
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: _PhotoRemoveButton(
                                        onTap: onRemove,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Positioned(
                      left: 8,
                      top: 50,
                      child: _PhotoNavButton(
                        key: const ValueKey('photo-previous'),
                        icon: Icons.chevron_left,
                        onTap: onPrevious,
                      ),
                    ),
                    Positioned(
                      left: 332,
                      top: 50,
                      child: _PhotoNavButton(
                        key: const ValueKey('photo-next'),
                        icon: Icons.chevron_right,
                        onTap: onNext,
                      ),
                    ),
                  ],
                  if (isPicking)
                    const Positioned.fill(
                      child: AbsorbPointer(
                        key: ValueKey('photo-loading'),
                        child: ColoredBox(
                          color: Color(0xB3FEFEFE),
                          child: Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: AppColors.darkGreenInk,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 236 + taExtra,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(AddProductsScreen.maxPhotos, (i) {
                return Container(
                  key: ValueKey('photo-dot-$i'),
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: i == activeDot
                        ? AppColors.darkGreenInk
                        : AppColors.dotInactive,
                    shape: BoxShape.circle,
                  ),
                );
              }),
            ),
          ),
          if (hasPhotos)
            Positioned(
              left: 16,
              right: 16,
              top: 246 + taExtra,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hold and drag to reorder photos',
                    style: AppTextStyles.profileMenuSub.copyWith(fontSize: 10),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 38,
                    child: ReorderableListView.builder(
                      scrollDirection: Axis.horizontal,
                      buildDefaultDragHandles: false,
                      padding: EdgeInsets.zero,
                      physics: const BouncingScrollPhysics(),
                      onReorder: onReorder,
                      itemCount: total,
                      proxyDecorator: (child, index, animation) {
                        return Material(
                          color: Colors.transparent,
                          elevation: 4,
                          borderRadius: BorderRadius.circular(8),
                          child: child,
                        );
                      },
                      itemBuilder: (context, index) {
                        final bool isExisting = index < existingImageUrls.length;
                        final Widget thumb = isExisting
                            ? Image.network(
                                existingImageUrls[index],
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Container(
                                  color: const Color(0xFFE6EFE1),
                                  alignment: Alignment.center,
                                  child: const Icon(Icons.image, size: 16),
                                ),
                              )
                            : Image.memory(
                                photos[index - existingImageUrls.length].bytes,
                                fit: BoxFit.cover,
                              );
                        return ReorderableDelayedDragStartListener(
                          key: ValueKey('photo-thumb-$index-${isExisting ? existingImageUrls[index] : photos[index - existingImageUrls.length].hashCode}'),
                          index: index,
                          child: GestureDetector(
                            onTap: () => onPreview(index),
                            child: Container(
                              width: 44,
                              height: 44,
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: index == currentPage
                                      ? AppColors.darkGreenInk
                                      : AppColors.fieldBorder,
                                  width: index == currentPage ? 2 : 1,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: thumb,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PhotoRemoveButton extends StatelessWidget {
  const _PhotoRemoveButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('photo-remove'),
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 22,
        height: 22,
        decoration: const BoxDecoration(
          color: AppColors.surface,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.close, size: 13, color: AppColors.textPrimary),
      ),
    );
  }
}

class _PhotoPreviewDialog extends StatelessWidget {
  const _PhotoPreviewDialog({this.photo, this.imageUrl});

  final ProductPhoto? photo;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SizedBox(
          width: double.maxFinite,
          height: (media.height * 0.6).clamp(240.0, 560.0).toDouble(),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: AppColors.darkGreenInk,
                  child: InteractiveViewer(
                    child: (imageUrl != null && imageUrl!.trim().isNotEmpty)
                        ? Image.network(
                            imageUrl!.trim(),
                            key: const ValueKey('photo-preview-image'),
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) =>
                                const Icon(
                              Icons.image_not_supported_outlined,
                              color: Colors.white54,
                              size: 48,
                            ),
                          )
                        : Image.memory(
                            photo?.bytes ?? Uint8List(0),
                            key: const ValueKey('photo-preview-image'),
                            fit: BoxFit.contain,
                          ),
                  ),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: GestureDetector(
                    key: const ValueKey('photo-preview-close'),
                    onTap: () => Navigator.of(context).pop(),
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close,
                        size: 18,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoNavButton extends StatelessWidget {
  const _PhotoNavButton({super.key, required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 24,
        height: 24,
        decoration: const BoxDecoration(
          color: AppColors.darkGreenInk,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 14, color: AppColors.limeAccent),
      ),
    );
  }
}

class _AddPhotoTile extends StatelessWidget {
  const _AddPhotoTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('add-photo'),
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 188,
        height: 127,
        decoration: const BoxDecoration(
          color: AppColors.addPhotoBg,
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        child: CustomPaint(
          painter: const _DashedBorderPainter(
            color: AppColors.chipActive,
            strokeWidth: 1.5,
            radius: 16,
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.add_a_photo_outlined,
                      size: 26,
                      color: AppColors.darkGreenInk,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      AppStrings.trOf(context, 'Add photo'),
                      maxLines: 1,
                      style: AppTextStyles.chipActiveLabel.copyWith(
                        fontSize: 14,
                        color: AppColors.darkGreenInk,
                      ),
                    ),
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

class _CardBackground extends StatelessWidget {
  const _CardBackground();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
    );
  }
}

class _SectionIcon extends StatelessWidget {
  const _SectionIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.listIconTile,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, size: 22, color: AppColors.listIconInk),
    );
  }
}

class _InputField extends StatelessWidget {
  const _InputField({
    required this.icon,
    required this.hint,
    this.width = 332,
    this.controller,
    this.focusNode,
    this.keyboardType,
    this.inputFormatters,
    this.textInputAction,
    this.onSubmitted,
    this.fieldKey,
  });

  final IconData icon;
  final String hint;
  final double width;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 41,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.fieldFillSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.fieldBorderSoft),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.inputInkSoft),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              focusNode: focusNode,
              keyboardType: keyboardType,
              inputFormatters: inputFormatters,
              textInputAction: textInputAction,
              onSubmitted: onSubmitted,
              // Keeps the input box visible above the keyboard when focused
              scrollPadding: const EdgeInsets.only(bottom: 220),
              style: AppTextStyles.inputInkSoft,
              cursorColor: AppColors.inputCaret,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: hint,
                hintStyle: AppTextStyles.inputHintSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.chipActive : AppColors.surface,
          borderRadius: BorderRadius.circular(15),
          border: selected ? null : Border.all(color: AppColors.chipBorder),
        ),
        child: Text(
          label,
          style: selected
              ? AppTextStyles.chipActiveLabel
              : AppTextStyles.chipLabel.copyWith(
                  color: AppColors.tabUnselectedText,
                ),
        ),
      ),
    );
  }
}

class _QuantityDialog extends StatefulWidget {
  const _QuantityDialog({required this.initialQuantity, required this.unit});

  final int initialQuantity;
  final String unit;

  @override
  State<_QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<_QuantityDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.initialQuantity}');
  }

  @override
  void dispose() {
    // Disposed with the dialog's own State, i.e. only after the route has
    // fully unmounted. Disposing right after `showDialog` returns runs while
    // the exit animation is still rebuilding the TextField and corrupts the
    // element tree ("_dependents.isEmpty" red screen).
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('qty-dialog'),
      backgroundColor: AppColors.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        AppStrings.trOf(context, 'Enter Available Quantity'),
        style: AppTextStyles.sectionHeader,
      ),
      content: TextField(
        key: const Key('qty-dialog-input'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          suffixText: widget.unit,
          hintText: AppStrings.trOf(context, 'e.g. 50'),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('qty-dialog-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppStrings.trOf(context, 'Cancel')),
        ),
        ElevatedButton(
          key: const Key('qty-dialog-set'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.darkGreenInk,
            foregroundColor: AppColors.cardWhite,
          ),
          onPressed: () {
            final parsed = int.tryParse(_controller.text.trim());
            // Dismiss the keyboard before popping so the viewInsets change
            // does not interleave with the route's exit animation.
            FocusScope.of(context).unfocus();
            Navigator.of(context).pop(parsed);
          },
          child: Text(AppStrings.trOf(context, 'Set')),
        ),
      ],
    );
  }
}

class _QtyStepper extends StatefulWidget {
  const _QtyStepper({
    required this.quantity,
    required this.unit,
    required this.onDecrement,
    required this.onIncrement,
    required this.onTapValue,
  });

  final int quantity;
  final String unit;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onTapValue;

  @override
  State<_QtyStepper> createState() => _QtyStepperState();
}

class _QtyStepperState extends State<_QtyStepper> {
  Timer? _repeatTimer;

  void _startRepeating(VoidCallback action) {
    _repeatTimer?.cancel();
    _repeatTimer = Timer.periodic(
      const Duration(milliseconds: 90),
      (_) => action(),
    );
  }

  void _stopRepeating() {
    _repeatTimer?.cancel();
    _repeatTimer = null;
  }

  @override
  void dispose() {
    _stopRepeating();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 332,
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 15),
      decoration: BoxDecoration(
        color: AppColors.darkGreenInk,
        borderRadius: BorderRadius.circular(50),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          GestureDetector(
            key: const Key('qty-minus'),
            onTap: widget.onDecrement,
            onLongPressStart: (_) => _startRepeating(widget.onDecrement),
            onLongPressEnd: (_) => _stopRepeating(),
            onLongPressCancel: _stopRepeating,
            behavior: HitTestBehavior.opaque,
            child: Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.fabLime,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.remove,
                size: 18,
                color: AppColors.darkGreenInk,
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              key: const Key('qty-display'),
              onTap: widget.onTapValue,
              behavior: HitTestBehavior.opaque,
              child: Center(
                child: Text(
                  '${widget.quantity} ${widget.unit}',
                  style: AppTextStyles.qtyValue,
                ),
              ),
            ),
          ),
          GestureDetector(
            key: const Key('qty-plus'),
            onTap: widget.onIncrement,
            onLongPressStart: (_) => _startRepeating(widget.onIncrement),
            onLongPressEnd: (_) => _stopRepeating(),
            onLongPressCancel: _stopRepeating,
            behavior: HitTestBehavior.opaque,
            child: Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.fabLime,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.add,
                size: 18,
                color: AppColors.darkGreenInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.dotColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color dotColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.chipActive : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: selected ? null : Border.all(color: AppColors.chipBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: selected ? AppColors.chipActiveText : dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: selected
                    ? AppTextStyles.chipActiveLabel
                    : AppTextStyles.chipLabel.copyWith(
                        color: AppColors.tabUnselectedText,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({
    required this.color,
    required this.strokeWidth,
    required this.radius,
  });

  final Color color;
  final double strokeWidth;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final rrect = RRect.fromRectAndRadius(
      (Offset.zero & size).inflate(strokeWidth / 2),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    const dash = 7.0;
    const gap = 5.0;
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + dash), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      color != oldDelegate.color ||
      strokeWidth != oldDelegate.strokeWidth ||
      radius != oldDelegate.radius;
}
