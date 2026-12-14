import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../data/api_error.dart';
import '../data/product_image_url.dart';
import '../data/product_store.dart';
import '../data/seller_product_repository.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../widgets/artboard.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';

typedef ProductEditor = Future<Product> Function(Product product);

/// Edit an existing product. Prefills details and allows updating product
/// photos. Pops with the saved [Product] so the caller can refresh its view.
class EditProductScreen extends StatefulWidget {
  const EditProductScreen({
    super.key,
    required this.product,
    this.productEditor,
  });

  final Product product;
  final ProductEditor? productEditor;

  static const double designWidth = 412;
  static const double designHeight = 980;
  static const int maxPhotos = 5;

  @override
  State<EditProductScreen> createState() => _EditProductScreenState();
}

class _EditProductScreenState extends State<EditProductScreen> {
  late final TextEditingController _name;
  late final TextEditingController _price;
  late final TextEditingController _description;

  late Product _product;
  late String _category;
  late String _unit;
  late int _quantity;
  bool _saving = false;
  bool _pickingPhoto = false;
  final List<String> _existingImageUrls = <String>[];
  final List<ProductPhoto> _newPhotos = <ProductPhoto>[];

  static const List<String> _categories = <String>[
    'Vegetables',
    'Fruits',
    'Grains & pulses',
  ];
  static const List<String> _units = <String>[
    'kg',
    'g',
    'pc',
    'dozen',
    'bundle',
    'L',
    'ml',
  ];

  @override
  void initState() {
    super.initState();
    _product = widget.product;
    _name = TextEditingController(text: _product.name);
    _price = TextEditingController(
      text: _product.price == _product.price.roundToDouble()
          ? _product.price.toStringAsFixed(0)
          : _product.price.toStringAsFixed(2),
    );
    _description = TextEditingController(text: _product.description);
    _category = _categories.contains(_product.category)
        ? _product.category
        : _categories.first;
    _unit = _units.contains(_product.unit) ? _product.unit : _units.first;
    _quantity = _product.quantity;
    _existingImageUrls.addAll(
      _product.imageUrls.where((String u) => u.trim().isNotEmpty),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _description.dispose();
    super.dispose();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  int get _photoCount => _existingImageUrls.length + _newPhotos.length;

  Future<void> _pickPhoto() async {
    if (_pickingPhoto) return;
    if (_photoCount >= EditProductScreen.maxPhotos) {
      _showError(AppStrings.trOf(context, 'You can add up to 5 photos.'));
      return;
    }
    setState(() => _pickingPhoto = true);
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (!mounted || file == null) return;
      final Uint8List bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        _showError(
          AppStrings.trOf(context, 'Could not read that image. Try another.'),
        );
        return;
      }
      setState(() {
        _newPhotos.add(ProductPhoto(bytes: bytes, filename: file.name));
      });
    } catch (_) {
      if (mounted) {
        _showError(
          AppStrings.trOf(context, 'Could not open the photo picker.'),
        );
      }
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  void _removeNewPhoto(int index) {
    setState(() => _newPhotos.removeAt(index));
  }

  void _removeExistingImage(int index) {
    setState(() => _existingImageUrls.removeAt(index));
  }

  Future<void> _save() async {
    if (_saving) return;

    final String name = _name.text.trim();
    if (name.isEmpty) {
      _showError(AppStrings.trOf(context, 'Enter a product name.'));
      return;
    }
    final double? price = double.tryParse(_price.text.trim());
    if (price == null || price <= 0) {
      _showError(
        AppStrings.trOf(context, 'Enter a valid price greater than 0.'),
      );
      return;
    }

    final Product next = _product.copyWith(
      name: name,
      price: price,
      category: _category,
      unit: _unit,
      quantity: _quantity,
      description: _description.text.trim(),
      photos: List<ProductPhoto>.unmodifiable(_newPhotos),
      imageUrls: List<String>.unmodifiable(_existingImageUrls),
    );

    setState(() => _saving = true);
    try {
      final Product saved = await (widget.productEditor ?? _updateRemote)(next);
      ProductStore.instance.updateProduct(saved);
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showError(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showError(
        AppStrings.trOf(
          context,
          'Could not save the product. Please try again.',
        ),
      );
    }
  }

  Future<Product> _updateRemote(Product product) {
    return SellerProductRepository().updateProduct(product);
  }

  @override
  Widget build(BuildContext context) {
    final bool isKeyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      behavior: HitTestBehavior.translucent,
      child: Scaffold(
        backgroundColor: AppColors.homeBg,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Positioned.fill(
                child: Artboard(
                  designWidth: EditProductScreen.designWidth,
                  designHeight: EditProductScreen.designHeight,
                  scrollable: true,
                  keyboardBottomInset: isKeyboardOpen ? 88 : 0,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 24,
                        child: PageHeader(
                          title: AppStrings.trOf(context, 'Edit product'),
                        ),
                      ),

                      // 1. Product photo preview / picker.
                      Positioned(
                        left: 24,
                        top: 76,
                        right: 24,
                        child: _CoverCard(
                          product: _product,
                          existingImageUrls: _existingImageUrls,
                          newPhotos: _newPhotos,
                          picking: _pickingPhoto,
                          onAddPhoto: _pickPhoto,
                          onRemoveExisting: _removeExistingImage,
                          onRemoveNew: _removeNewPhoto,
                        ),
                      ),

                      // 2. Details form card.
                      Positioned(
                        left: 24,
                        top: 300,
                        right: 24,
                        child: _FormCard(
                          category: _category,
                          unit: _unit,
                          quantity: _quantity,
                          nameController: _name,
                          priceController: _price,
                          descriptionController: _description,
                          onCategoryChanged: (value) {
                            if (value != null) {
                              setState(() => _category = value);
                            }
                          },
                          onUnitChanged: (value) {
                            if (value != null) {
                              setState(() => _unit = value);
                            }
                          },
                          onQuantityChanged: (value) {
                            setState(() => _quantity = value);
                          },
                        ),
                      ),

                      // 3. Save button.
                      Positioned(
                        left: 24,
                        right: 24,
                        top: 868,
                        height: 52,
                        child: GestureDetector(
                          key: const ValueKey('edit-product-save'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _saving ? null : _save,
                          child: HoverPress.button(
                            enabled: !_saving,
                            child: Container(
                              alignment: Alignment.center,
                              decoration: const BoxDecoration(
                                borderRadius: BorderRadius.all(
                                  Radius.circular(21),
                                ),
                                gradient: LinearGradient(
                                  colors: [
                                    Color(0xFF0F4324),
                                    Color(0xFF28AA59),
                                  ],
                                ),
                              ),
                              child: _saving
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      AppStrings.trOf(context, 'Save changes'),
                                      style: const TextStyle(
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
                    ],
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

class _CoverCard extends StatelessWidget {
  const _CoverCard({
    required this.product,
    required this.existingImageUrls,
    required this.newPhotos,
    required this.picking,
    required this.onAddPhoto,
    required this.onRemoveExisting,
    required this.onRemoveNew,
  });

  final Product product;
  final List<String> existingImageUrls;
  final List<ProductPhoto> newPhotos;
  final bool picking;
  final VoidCallback onAddPhoto;
  final ValueChanged<int> onRemoveExisting;
  final ValueChanged<int> onRemoveNew;

  @override
  Widget build(BuildContext context) {
    final bool hasImages = existingImageUrls.isNotEmpty || newPhotos.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6E4),
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        border: Border.all(color: const Color(0xFFDDE8CE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  AppStrings.trOf(context, 'Product Photos'),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.darkGreenInk,
                  ),
                ),
              ),
              GestureDetector(
                key: const ValueKey('edit-product-add-photo'),
                behavior: HitTestBehavior.opaque,
                onTap: picking ? null : onAddPhoto,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.darkCard,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    picking
                        ? AppStrings.trOf(context, 'Loading...')
                        : AppStrings.trOf(context, 'Add photo'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!hasImages)
            Container(
              height: 120,
              width: double.infinity,
              decoration: BoxDecoration(
                color: _categoryColor(product.category).withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.image_not_supported_outlined,
                    size: 34,
                    color: Color(0xFF6E8C5D),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    AppStrings.trOf(context, 'No image'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF6E8C5D),
                    ),
                  ),
                ],
              ),
            )
          else
            SizedBox(
              height: 120,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: existingImageUrls.length + newPhotos.length,
                separatorBuilder: (context, index) => const SizedBox(width: 10),
                itemBuilder: (BuildContext context, int index) {
                  final bool isExisting = index < existingImageUrls.length;
                  final Widget image = isExisting
                      ? Image.network(
                          optimizeProductImageUrl(
                            existingImageUrls[index],
                            width: 400,
                          ),
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              _fallback(),
                        )
                      : Image.memory(
                          newPhotos[index - existingImageUrls.length].bytes,
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                        );
                  return Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: image,
                      ),
                      Positioned(
                        right: 4,
                        top: 4,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => isExisting
                              ? onRemoveExisting(index)
                              : onRemoveNew(index - existingImageUrls.length),
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: const BoxDecoration(
                              color: Color(0xCC000000),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _fallback() {
    return Container(
      width: 120,
      height: 120,
      color: const Color(0xFFE6EFE1),
      alignment: Alignment.center,
      child: const Icon(
        Icons.image_not_supported_outlined,
        size: 28,
        color: Color(0xFF6E8C5D),
      ),
    );
  }

  static Color _categoryColor(String category) {
    switch (category) {
      case 'Fruits':
        return const Color(0xFFE2A84B);
      case 'Grains & pulses':
        return const Color(0xFFB89B5E);
      default:
        return const Color(0xFF7BAE5A);
    }
  }
}

class _FormCard extends StatelessWidget {
  const _FormCard({
    required this.category,
    required this.unit,
    required this.quantity,
    required this.nameController,
    required this.priceController,
    required this.descriptionController,
    required this.onCategoryChanged,
    required this.onUnitChanged,
    required this.onQuantityChanged,
  });

  final String category;
  final String unit;
  final int quantity;
  final TextEditingController nameController;
  final TextEditingController priceController;
  final TextEditingController descriptionController;
  final ValueChanged<String?> onCategoryChanged;
  final ValueChanged<String?> onUnitChanged;
  final ValueChanged<int> onQuantityChanged;

  static const List<String> _categories = <String>[
    'Vegetables',
    'Fruits',
    'Grains & pulses',
  ];
  static const List<String> _units = <String>[
    'kg',
    'g',
    'pc',
    'dozen',
    'bundle',
    'L',
    'ml',
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(color: const Color(0x12000000)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Product Details',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.darkGreenInk,
            ),
          ),
          const SizedBox(height: 14),
          _label('Product Name'),
          const SizedBox(height: 8),
          _textField(
            nameController,
            fieldKey: const ValueKey('edit-product-name'),
            hint: 'e.g. Fresh Tomato',
          ),
          const SizedBox(height: 16),
          _label('Category'),
          const SizedBox(height: 8),
          _Dropdown(
            value: category,
            items: _categories,
            onChanged: onCategoryChanged,
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Price'),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('edit-product-price'),
                      controller: priceController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      decoration: _inputDecoration(hint: '0'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Unit'),
                    const SizedBox(height: 8),
                    _Dropdown(
                      value: unit,
                      items: _units,
                      onChanged: onUnitChanged,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _label('Quantity'),
          const SizedBox(height: 8),
          Row(
            children: [
              _QuantityButton(
                icon: Icons.remove,
                onTap: () {
                  if (quantity > 1) onQuantityChanged(quantity - 1);
                },
              ),
              Expanded(
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  color: const Color(0xFFF4F8EE),
                  child: Text(
                    '$quantity',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.darkGreenInk,
                    ),
                  ),
                ),
              ),
              _QuantityButton(
                icon: Icons.add,
                onTap: () => onQuantityChanged(quantity + 1),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _label('Description'),
          const SizedBox(height: 8),
          _textField(
            descriptionController,
            fieldKey: const ValueKey('edit-product-description'),
            hint: 'Add a short description...',
            maxLines: 5,
            minLines: 4,
          ),
        ],
      ),
    );
  }

  static Widget _label(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Color(0xFF465045),
      ),
    );
  }

  static Widget _textField(
    TextEditingController controller, {
    Key? fieldKey,
    required String hint,
    int maxLines = 1,
    int minLines = 1,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      minLines: minLines,
      maxLines: maxLines,
      decoration: _inputDecoration(hint: hint),
    );
  }

  static InputDecoration _inputDecoration({required String hint}) {
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: const Color(0xFFF8FAF5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE0E7D8)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE0E7D8)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF95B27D)),
      ),
    );
  }
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String value;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      items: items
          .map(
            (String item) =>
                DropdownMenuItem<String>(value: item, child: Text(item)),
          )
          .toList(),
      onChanged: onChanged,
      decoration: _FormCard._inputDecoration(hint: ''),
    );
  }
}

class _QuantityButton extends StatelessWidget {
  const _QuantityButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFFE0E7D8)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 20, color: AppColors.darkGreenInk),
      ),
    );
  }
}
