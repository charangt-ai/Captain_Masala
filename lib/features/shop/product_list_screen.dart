import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/services/database_service.dart';
import '../../../core/services/cart_service.dart';
import '../../../core/theme.dart';
import '../../../core/permissions.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/models/product.dart';
import '../../../core/models/product_category.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'widgets/shop_search_bar.dart';
import 'widgets/product_card.dart';
import 'cart_screen.dart';

class ProductListScreen extends StatefulWidget {
  final ProductCategory category;

  const ProductListScreen({Key? key, required this.category}) : super(key: key);

  @override
  State<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends State<ProductListScreen> {
  @override
  Widget build(BuildContext context) {
    final db = Provider.of<DatabaseService>(context);
    final cartService = Provider.of<CartService>(context);
    final isSuperAdmin = Permissions.isSuperAdmin(db.currentUserProfile?.role);
    
    // Filter logic: Uses the centralized db.getProductsForCategory method
    List<Product> categoryProducts = db.getProductsForCategory(widget.category.id);

    return Scaffold(
      backgroundColor: AppColors.shopBackground,
      appBar: AppBar(
        backgroundColor: AppColors.primaryRed,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.category.name,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        actions: [
          if (isSuperAdmin)
            IconButton(
              icon: const Icon(Icons.add_circle_outline, color: Colors.white),
              onPressed: () => _showAddEditProductDialog(context),
            ),
          Consumer<CartService>(
            builder: (context, cart, child) {
              return Stack(
                alignment: Alignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.shopping_cart_outlined, color: Colors.white),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const CartScreen()),
                      );
                    },
                  ),
                  if (cart.totalItems > 0)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${cart.totalItems}',
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0),
        child: Column(
          children: [
            const SizedBox(height: 16),
            ShopSearchBar(hintText: 'Search in ${widget.category.name}...'),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.category.name,
                  style: const TextStyle(
                    color: AppColors.primaryRed,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                    fontSize: 12,
                  ),
                ),
                Text(
                  '${categoryProducts.length} items',
                  style: const TextStyle(color: AppColors.textLight, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: GridView.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: ResponsiveLayout.gridCount(context, mobile: 2, tablet: 3, desktop: 4, wide: 5),
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: ResponsiveLayout.isDesktop(context) ? 0.78 : 0.70, // Adjusted for image + text + button
                ),
                itemCount: categoryProducts.length,
                itemBuilder: (context, index) {
                  final product = categoryProducts[index];
                  final originalPrice = product.originalPrice > 0 ? product.originalPrice : product.wholesalePrice * 1.5;
                  double availableStock = 0.0;
                  if (product.masterProductId.isNotEmpty) {
                    try {
                      final master = db.masterProducts.firstWhere((m) => m.id == product.masterProductId);
                      availableStock = master.totalStockKg;
                    } catch (e) {
                      availableStock = product.remainingStock;
                    }
                  } else {
                    availableStock = product.remainingStock;
                  }
                  final isAvailable = availableStock > 0;
                  
                  int discountPercent = 0;
                  if (originalPrice > product.wholesalePrice) {
                    discountPercent = ((originalPrice - product.wholesalePrice) / originalPrice * 100).round();
                  }

                  final cartQuantity = cartService.items[product.id]?.quantity ?? 0;

                  return Stack(
                    children: [
                      ShopProductCard(
                        product: product,
                        isAvailable: isAvailable,
                        discountPercentage: discountPercent > 0 ? '$discountPercent% OFF' : 'NA',
                        originalPrice: originalPrice,
                        cartQuantity: cartQuantity,
                        onAdd: () {
                          cartService.addItem(product);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('${product.name} added to cart'),
                              duration: const Duration(seconds: 1),
                            ),
                          );
                        },
                        onIncrement: () {
                          cartService.addItem(product);
                        },
                        onDecrement: () {
                          if (cartQuantity > 0) {
                            cartService.updateQuantity(product.id, cartQuantity - 1);
                          }
                        },
                      ),
                      if (isSuperAdmin)
                        Positioned(
                          top: 4,
                          left: 4,
                          child: GestureDetector(
                            onTap: () => _showAddEditProductDialog(context, product),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.9),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.1),
                                    blurRadius: 4,
                                  )
                                ],
                              ),
                              child: const Icon(Icons.edit, size: 16, color: AppColors.primaryRed),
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
      ),
    );
  }

  void _showAddEditProductDialog(BuildContext context, [Product? product]) {
    final bool isEditing = product != null;
    final nameController = TextEditingController(text: product?.name ?? '');
    final packSizeController = TextEditingController(text: product?.packSize ?? widget.category.name);
    final wholesalePriceController = TextEditingController(text: product?.wholesalePrice.toString() ?? '');
    final originalPriceController = TextEditingController(text: product?.originalPrice.toString() ?? '');
    final costPriceController = TextEditingController(text: product?.costPrice.toString() ?? '');
    final stockController = TextEditingController(text: product?.remainingStock.toString() ?? '100');
    
    Uint8List? selectedImageBytes;
    String currentImageUrl = product?.imageUrl ?? '';
    final dbInit = Provider.of<DatabaseService>(context, listen: false);
    final sortedMasters = [...dbInit.masterProducts]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    String selectedMasterId = (isEditing &&
            product!.masterProductId.isNotEmpty &&
            sortedMasters.any((m) => m.id == product.masterProductId))
        ? product.masterProductId
        : '__auto__';

    showDialog(
      context: context,
      builder: (dialogCtx) {
        String? validationError;
        bool isSaving = false;
        return StatefulBuilder(
          builder: (context, setState) {
            InputDecoration fieldDeco(String label, {String? hint, String? prefix, IconData? icon}) {
              return InputDecoration(
                labelText: label,
                hintText: hint,
                prefixText: prefix,
                prefixIcon: icon != null ? Icon(icon, size: 18, color: Colors.grey.shade600) : null,
                isDense: true,
                filled: true,
                fillColor: Colors.grey.shade50,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.primaryRed, width: 1.5),
                ),
              );
            }

            return Dialog(
              insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                      decoration: const BoxDecoration(
                        color: AppColors.primaryRed,
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              isEditing ? Icons.edit_outlined : Icons.add_business_outlined,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isEditing ? 'Edit Product' : 'Add New Product',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  widget.category.name,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.85),
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(dialogCtx),
                            icon: const Icon(Icons.close, color: Colors.white),
                            tooltip: 'Close',
                          ),
                        ],
                      ),
                    ),

                    // Scrollable Form Body
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Image Picker
                            Center(
                              child: GestureDetector(
                                onTap: () async {
                                  final picker = ImagePicker();
                                  final pickedFile = await picker.pickImage(
                                    source: ImageSource.gallery,
                                    maxWidth: 400,
                                    maxHeight: 400,
                                    imageQuality: 60,
                                  );
                                  if (pickedFile != null) {
                                    final pickedBytes = await pickedFile.readAsBytes();
                                    setState(() {
                                      selectedImageBytes = pickedBytes;
                                    });
                                  }
                                },
                                child: Stack(
                                  children: [
                                    Container(
                                      height: 104,
                                      width: 104,
                                      decoration: BoxDecoration(
                                        color: Colors.grey.shade100,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: selectedImageBytes != null || currentImageUrl.isNotEmpty
                                              ? AppColors.primaryRed.withValues(alpha: 0.5)
                                              : Colors.grey.shade300,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: selectedImageBytes != null
                                          ? ClipRRect(
                                              borderRadius: BorderRadius.circular(12),
                                              child: Image.memory(selectedImageBytes!, fit: BoxFit.cover),
                                            )
                                          : currentImageUrl.isNotEmpty
                                              ? ClipRRect(
                                                  borderRadius: BorderRadius.circular(12),
                                                  child: currentImageUrl.startsWith('data:image')
                                                      ? Image.memory(
                                                          base64Decode(currentImageUrl.split(',')[1]),
                                                          fit: BoxFit.cover,
                                                          errorBuilder: (context, error, stackTrace) => const Center(
                                                            child: Icon(Icons.broken_image, size: 36, color: Colors.grey),
                                                          ),
                                                        )
                                                      : const Center(child: Icon(Icons.broken_image, color: Colors.grey)),
                                                )
                                              : Column(
                                                  mainAxisAlignment: MainAxisAlignment.center,
                                                  children: [
                                                    Icon(Icons.add_a_photo_outlined, size: 28, color: Colors.grey.shade600),
                                                    const SizedBox(height: 6),
                                                    Text(
                                                      'Add Photo',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w600,
                                                        color: Colors.grey.shade600,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                    ),
                                    Positioned(
                                      right: 4,
                                      bottom: 4,
                                      child: Container(
                                        padding: const EdgeInsets.all(5),
                                        decoration: const BoxDecoration(
                                          color: AppColors.primaryRed,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.camera_alt, size: 12, color: Colors.white),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),

                            if (validationError != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                margin: const EdgeInsets.only(bottom: 12),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Colors.red.shade200),
                                ),
                                child: Text(
                                  validationError!,
                                  style: TextStyle(color: Colors.red.shade800, fontSize: 12, fontWeight: FontWeight.w500),
                                ),
                              ),
                            ],

                            if (sortedMasters.isNotEmpty) ...[
                              DropdownButtonFormField<String>(
                                value: selectedMasterId,
                                isExpanded: true,
                                decoration: fieldDeco('Catalog Group (Master Product)', icon: Icons.category_outlined),
                                items: [
                                  const DropdownMenuItem(
                                    value: '__auto__',
                                    child: Text('Auto-match or Create New Group', overflow: TextOverflow.ellipsis),
                                  ),
                                  ...sortedMasters.map(
                                    (m) => DropdownMenuItem(
                                      value: m.id,
                                      child: Text(m.name, overflow: TextOverflow.ellipsis),
                                    ),
                                  ),
                                ],
                                onChanged: (val) {
                                  if (val == null) return;
                                  setState(() {
                                    selectedMasterId = val;
                                    if (!isEditing && val != '__auto__') {
                                      final m = sortedMasters.firstWhere((e) => e.id == val);
                                      final ps = packSizeController.text.trim();
                                      if (nameController.text.trim().isEmpty ||
                                          sortedMasters.any((other) => nameController.text.trim().toUpperCase().startsWith(other.name.toUpperCase()))) {
                                        nameController.text = ps.isNotEmpty ? '${m.name} ${ps.toUpperCase()}' : m.name;
                                      }
                                    }
                                  });
                                },
                              ),
                              const SizedBox(height: 12),
                            ],

                            TextField(
                              controller: nameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: fieldDeco('Product Name *', hint: 'e.g. Chilli Powder', icon: Icons.label_outline),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: packSizeController,
                              decoration: fieldDeco('Pack Size', hint: 'e.g. 50g, 100g, 1kg', icon: Icons.scale_outlined),
                            ),
                            const SizedBox(height: 12),

                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: wholesalePriceController,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: fieldDeco('Selling Price *', prefix: '₹ '),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: originalPriceController,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: fieldDeco('Original MRP', prefix: '₹ '),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: costPriceController,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: fieldDeco('Cost Price', hint: 'Making cost', prefix: '₹ '),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: stockController,
                                    keyboardType: TextInputType.number,
                                    decoration: fieldDeco('Stock Qty', hint: '100', icon: Icons.inventory_2_outlined),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Footer Actions
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade50,
                        border: Border(top: BorderSide(color: Colors.grey.shade200)),
                      ),
                      child: Row(
                        children: [
                          if (isEditing)
                            TextButton.icon(
                              onPressed: () async {
                                final confirm = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text('Delete Product'),
                                    content: const Text('Are you sure you want to delete this variant?'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                                      ElevatedButton(
                                        style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                                        onPressed: () => Navigator.pop(c, true),
                                        child: const Text('Delete'),
                                      ),
                                    ],
                                  ),
                                );

                                if (confirm == true && context.mounted) {
                                  Provider.of<DatabaseService>(context, listen: false).deleteProduct(product!.id);
                                  Navigator.pop(dialogCtx);
                                }
                              },
                              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                              label: const Text('Delete', style: TextStyle(color: Colors.red)),
                            ),
                          const Spacer(),
                          OutlinedButton(
                            onPressed: () => Navigator.pop(dialogCtx),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.grey.shade700,
                              side: BorderSide(color: Colors.grey.shade300),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            ),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton.icon(
                            onPressed: isSaving ? null : () async {
                              if (nameController.text.trim().isEmpty || wholesalePriceController.text.trim().isEmpty) {
                                setState(() {
                                  validationError = 'Please enter both Product Name and Selling Price.';
                                });
                                return;
                              }
                              setState(() {
                                isSaving = true;
                                validationError = null;
                              });

                              String newImageUrl = currentImageUrl;
                              if (selectedImageBytes != null) {
                                try {
                                  final bytes = selectedImageBytes!;

                                  // Enforce pure Dart compression to fix PNG issues
                                  img.Image? decodedImage = img.decodeImage(bytes);
                                  if (decodedImage != null) {
                                    // Resize if too large
                                    if (decodedImage.width > 400 || decodedImage.height > 400) {
                                      decodedImage = img.copyResize(decodedImage, width: 400);
                                    }

                                    // Encode to JPEG with compression
                                    final compressedBytes = img.encodeJpg(decodedImage, quality: 60);
                                    final base64String = base64Encode(compressedBytes);
                                    newImageUrl = 'data:image/jpeg;base64,$base64String';
                        }
                      } catch (e) {
                        debugPrint('Error encoding image: $e');
                      }
                    }

                    final db = Provider.of<DatabaseService>(context, listen: false);

                    String masterId = selectedMasterId != '__auto__'
                        ? selectedMasterId
                        : (isEditing ? product!.masterProductId : '');

                    final newProduct = Product(
                      id: isEditing ? product!.id : DateTime.now().millisecondsSinceEpoch.toString(),
                      name: nameController.text.trim(),
                      packSize: packSizeController.text.trim(),
                      wholesalePrice: double.tryParse(wholesalePriceController.text.trim()) ?? 0.0,
                      originalPrice: double.tryParse(originalPriceController.text.trim()) ?? 0.0,
                      costPrice: double.tryParse(costPriceController.text.trim()) ?? 0.0,
                      remainingStock: double.tryParse(stockController.text.trim()) ?? 0.0,
                      categoryId: widget.category.id, // Enforce category attachment
                      isEnabled: product?.isEnabled ?? true,
                      imageUrl: newImageUrl,
                      masterProductId: masterId,
                    );

                    if (isEditing) {
                      await db.updateProduct(newProduct);
                      // Auto-sync the image to all other variants (e.g. 500g, 1kg)
                      if (selectedImageBytes != null) {
                        await db.updateImageForSimilarProducts(newProduct.name, newImageUrl);
                      }
                    } else {
                      final selectedMaster = selectedMasterId != '__auto__'
                          ? sortedMasters.firstWhere((e) => e.id == selectedMasterId)
                          : null;
                      await db.addProduct(
                        newProduct,
                        masterProductName: selectedMaster?.name,
                      );
                    }

                            if (context.mounted) Navigator.pop(dialogCtx);
                          },
                          icon: isSaving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.check, size: 18),
                          label: Text(isSaving ? 'Saving...' : (isEditing ? 'Update' : 'Save')),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryRed,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
      },
    );
  }
}
