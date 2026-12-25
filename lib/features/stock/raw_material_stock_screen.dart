import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../core/services/api_config.dart';
import '../../core/theme.dart';
import '../../core/widgets/responsive_layout.dart';
import 'raw_material_entry_screen.dart';
import 'raw_material_history_screen.dart';

class RawMaterialStockScreen extends StatefulWidget {
  const RawMaterialStockScreen({Key? key}) : super(key: key);

  @override
  State<RawMaterialStockScreen> createState() => _RawMaterialStockScreenState();
}

class _RawMaterialStockScreenState extends State<RawMaterialStockScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<dynamic> _inventory = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _fetchInventory();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetchInventory() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final storage = const FlutterSecureStorage();
      final token = await storage.read(key: 'jwt_token');

      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/inventory/raw-materials'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        List<dynamic> materials = [];

        if (decoded is List) {
          materials = decoded;
        } else if (decoded is Map<String, dynamic>) {
          final data = decoded['data'];
          if (data is List) {
            materials = data;
          } else if (data is Map) {
            materials = [data];
          }
        }

        setState(() {
          _inventory = materials;
          _isLoading = false;
        });
      } else {
        setState(() {
          _errorMessage = 'Failed to load stock: ${response.statusCode}';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Error: $e';
        _isLoading = false;
      });
    }
  }

  bool _isRawMasala(Map<String, dynamic> item) {
    final cat = (item['category'] ?? '').toString().toUpperCase();
    if (cat == 'RAW_MASALA' || cat == 'BLENDED_SPICE' || cat == 'GROUND_SPICE') {
      return true;
    }

    final supplier = (item['supplierName'] ?? '').toString();
    if (supplier.contains('[RAW_MASALA]')) {
      return true;
    }

    // Heuristic detection based on ground spice powder & masala blend terms
    final name = (item['name'] ?? '').toString().toLowerCase();
    if (name.contains('powder') ||
        name.contains('masala') ||
        name.contains('blend') ||
        name.contains('ground') ||
        name.contains('mix') ||
        name.contains('premix') ||
        name.contains('chilli powder') ||
        name.contains('chili powder') ||
        name.contains('pepper powder') ||
        name.contains('turmeric powder') ||
        name.contains('coriander powder')) {
      return true;
    }
    return false;
  }

  double _calculateValuation(List<dynamic> materials) {
    double total = 0.0;
    for (var item in materials) {
      final stock = (item['currentStock'] ?? 0.0).toDouble();
      final unitCost = (item['costPerUnit'] ?? item['unitPrice'] ?? 0.0).toDouble();
      final totalCost = (item['totalCost'] ?? 0.0).toDouble();

      if (unitCost > 0) {
        total += (stock * unitCost);
      } else if (totalCost > 0) {
        total += totalCost;
      }
    }
    return total;
  }

  String _cleanSupplierName(String? raw) {
    if (raw == null) return '';
    return raw.replaceAll('[RAW_MASALA]', '').trim();
  }

  Future<void> _showAddStockDialog(Map<String, dynamic> item, bool isRawMasala) async {
    final qtyController = TextEditingController();
    final rateController = TextEditingController(
      text: (item['costPerUnit'] ?? item['unitPrice'] ?? '').toString(),
    );
    final cleanSupplier = _cleanSupplierName(item['supplierName']);
    final supplierController = TextEditingController(text: cleanSupplier);
    final formKey = GlobalKey<FormState>();
    final currentStock = (item['currentStock'] ?? 0.0).toDouble();
    final unit = item['unit'] ?? 'kg';
    final materialId = item['_id'] ?? item['id'];
    bool isSaving = false;
    String? dialogError;

    final added = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final additionalQty = double.tryParse(qtyController.text.trim()) ?? 0.0;
          final previewStock = currentStock + additionalQty;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: isRawMasala ? Colors.orange.shade100 : Colors.green.shade100,
                  child: Icon(
                    isRawMasala ? Icons.blender : Icons.eco,
                    size: 18,
                    color: isRawMasala ? Colors.deepOrange.shade800 : Colors.green.shade800,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Restock: ${item['name']}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.blue.shade200),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Current Stock:'),
                          Text(
                            '$currentStock $unit',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ],
                      ),
                    ),
                    if (dialogError != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.red.shade300),
                        ),
                        child: Text(
                          dialogError!,
                          style: TextStyle(color: Colors.red.shade900, fontSize: 12),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: qtyController,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: 'Quantity to Add ($unit)',
                        hintText: 'e.g. 10 or 25.5',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.add_shopping_cart),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setDialogState(() {}),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return 'Please enter quantity';
                        final num = double.tryParse(val.trim());
                        if (num == null || num <= 0) return 'Quantity must be greater than 0';
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: rateController,
                      decoration: InputDecoration(
                        labelText: 'Cost per Unit (₹/$unit)',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.currency_rupee),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: supplierController,
                      decoration: const InputDecoration(
                        labelText: 'Supplier Name (Optional)',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.local_shipping_outlined),
                      ),
                    ),
                    if (additionalQty > 0) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.green.shade200),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Updated Stock will be:', style: TextStyle(fontSize: 12)),
                            Text(
                              '${previewStock.toStringAsFixed(1)} $unit',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.green.shade800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        if (materialId == null) {
                          setDialogState(() {
                            dialogError = 'Invalid material ID';
                          });
                          return;
                        }

                        setDialogState(() {
                          isSaving = true;
                          dialogError = null;
                        });

                        try {
                          final storage = const FlutterSecureStorage();
                          final token = await storage.read(key: 'jwt_token');
                          final addQty = double.tryParse(qtyController.text.trim()) ?? 0.0;
                          final newRate = double.tryParse(rateController.text.trim()) ??
                              (item['costPerUnit'] ?? 0.0);
                          final newTotalStock = currentStock + addQty;

                          final inputSupplier = supplierController.text.trim();
                          final finalSupplier = isRawMasala
                              ? (inputSupplier.isEmpty ? '[RAW_MASALA]' : '[RAW_MASALA] $inputSupplier')
                              : inputSupplier.replaceAll('[RAW_MASALA]', '').trim();

                          // Update existing material stock using live PUT endpoint
                          final res = await http.put(
                            Uri.parse('${ApiConfig.baseUrl}/inventory/raw-materials/$materialId'),
                            headers: {
                              'Content-Type': 'application/json',
                              if (token != null) 'Authorization': 'Bearer $token',
                            },
                            body: json.encode({
                              'name': item['name'],
                              'currentStock': newTotalStock,
                              'unit': unit,
                              'costPerUnit': newRate,
                              'totalCost': newTotalStock * newRate,
                              'gst': item['gst'] ?? 0,
                              'category': isRawMasala ? 'RAW_MASALA' : 'CORE_SPICE',
                              'supplierName': finalSupplier,
                            }),
                          );

                          if (res.statusCode == 200 || res.statusCode == 201) {
                            Navigator.pop(ctx, true);
                          } else {
                            setDialogState(() {
                              isSaving = false;
                              dialogError = 'Server error (${res.statusCode}): ${res.body}';
                            });
                          }
                        } catch (e) {
                          setDialogState(() {
                            isSaving = false;
                            dialogError = 'Failed to connect: $e';
                          });
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: isRawMasala ? Colors.deepOrange : AppColors.primaryRed,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Add to Stock'),
              ),
            ],
          );
        },
      ),
    );

    if (added == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added stock to ${item['name']} successfully!'),
          backgroundColor: Colors.green.shade800,
        ),
      );
      _fetchInventory();
    }
  }

  void _navigateToAddStock(RawMaterialSection section) async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RawMaterialEntryScreen(section: section),
      ),
    );
    if (result == true) {
      _fetchInventory();
    }
  }

  void _navigateToEditStock(Map<String, dynamic> item, bool isRawMasala) async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RawMaterialEntryScreen(
          initialData: item,
          section: isRawMasala ? RawMaterialSection.rawMasala : RawMaterialSection.pureSpice,
        ),
      ),
    );
    if (result == true) {
      _fetchInventory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pureMaterials = _inventory.where((item) => !_isRawMasala(item)).toList();
    final rawMasalas = _inventory.where((item) => _isRawMasala(item)).toList();

    final isPureTab = _tabController.index == 0;
    final fabThemeColor = isPureTab ? Colors.green.shade700 : Colors.deepOrange.shade700;
    final fabLabel = isPureTab ? 'Add Pure Material' : 'Add Raw Masala';
    final fabIcon = isPureTab ? Icons.eco : Icons.blender;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Raw Material Stock'),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(
              icon: const Icon(Icons.eco),
              text: 'Pure Spices (${pureMaterials.length})',
            ),
            Tab(
              icon: const Icon(Icons.blender),
              text: 'Raw Masalas (${rawMasalas.length})',
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _fetchInventory,
          )
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline, size: 48, color: Colors.red),
                      const SizedBox(height: 16),
                      Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _fetchInventory,
                        child: const Text('Retry'),
                      )
                    ],
                  ),
                )
              : ResponsiveContainer(
                  maxWidth: 1050,
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildSectionView(
                        pureMaterials,
                        'No pure raw materials found.',
                        false,
                      ),
                      _buildSectionView(
                        rawMasalas,
                        'No raw masalas / ground powders found.',
                        true,
                      ),
                    ],
                  ),
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          _navigateToAddStock(
            isPureTab ? RawMaterialSection.pureSpice : RawMaterialSection.rawMasala,
          );
        },
        icon: Icon(fabIcon),
        label: Text(fabLabel),
        backgroundColor: fabThemeColor,
        foregroundColor: Colors.white,
      ),
    );
  }

  Widget _buildSectionView(
    List<dynamic> materials,
    String emptyMessage,
    bool isRawMasalaSection,
  ) {
    // Strictly calculate valuation exclusively using materials belonging to this section
    final sectionValuation = _calculateValuation(materials);

    return RefreshIndicator(
      onRefresh: _fetchInventory,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: materials.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            // Section Valuation Card - ALWAYS pinned to the top of the respective tab
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isRawMasalaSection
                      ? [Colors.deepOrange.shade900, Colors.orange.shade800]
                      : [Colors.grey.shade900, Colors.blueGrey.shade800],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 3),
                  )
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isRawMasalaSection
                            ? 'RAW MASALAS SECTION VALUATION'
                            : 'PURE SPICES SECTION VALUATION',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '₹ ${sectionValuation.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isRawMasalaSection
                            ? 'Calculated exclusively from Raw Masalas stock & rates'
                            : 'Calculated exclusively from Pure Spices stock & rates',
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${materials.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'Materials',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          if (materials.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      isRawMasalaSection ? Icons.blender_outlined : Icons.eco_outlined,
                      size: 56,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      emptyMessage,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 15),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: () {
                        _navigateToAddStock(
                          isRawMasalaSection
                              ? RawMaterialSection.rawMasala
                              : RawMaterialSection.pureSpice,
                        );
                      },
                      icon: const Icon(Icons.add),
                      label: Text(
                        isRawMasalaSection ? 'Add Raw Masala' : 'Add Pure Material',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isRawMasalaSection
                            ? Colors.deepOrange.shade700
                            : Colors.green.shade700,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          final item = materials[index - 1];
          final name = item['name'] ?? 'Unknown';
          final stock = (item['currentStock'] ?? 0.0).toDouble();
          final unit = item['unit'] ?? 'kg';
          final unitPrice = (item['costPerUnit'] ?? item['unitPrice'] ?? 0.0).toDouble();
          final totalCost = (item['totalCost'] ?? 0.0).toDouble();
          final itemValuation = unitPrice > 0 ? (stock * unitPrice) : totalCost;
          final isLowStock = stock < 5.0;

          return Card(
            elevation: 2,
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RawMaterialHistoryScreen(
                      materialId: item['_id'],
                      materialName: name,
                    ),
                  ),
                );
              },
              leading: CircleAvatar(
                radius: 24,
                backgroundColor: isLowStock
                    ? Colors.red.shade100
                    : (isRawMasalaSection ? Colors.orange.shade100 : Colors.green.shade100),
                child: Icon(
                  isRawMasalaSection ? Icons.blender : Icons.eco,
                  color: isLowStock
                      ? Colors.red
                      : (isRawMasalaSection
                          ? Colors.deepOrange.shade800
                          : Colors.green.shade800),
                ),
              ),
              title: Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Unit: $unit',
                        style: TextStyle(color: Colors.grey.shade700, fontSize: 13)),
                    const SizedBox(height: 2),
                    Text(
                      unitPrice > 0
                          ? 'Price: ₹${unitPrice.toStringAsFixed(2)}/$unit'
                          : 'Price: Not Set',
                      style: TextStyle(
                        color: unitPrice > 0 ? Colors.blueGrey.shade800 : Colors.grey.shade500,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${stock.toStringAsFixed(1)} $unit left',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: isLowStock ? AppColors.outOfStockAlert : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Val: ₹${itemValuation.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: Colors.green.shade800,
                        ),
                      ),
                      if (isLowStock)
                        const Padding(
                          padding: EdgeInsets.only(top: 2.0),
                          child: Text(
                            'Low Stock',
                            style: TextStyle(
                              color: AppColors.outOfStockAlert,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) async {
                      if (value == 'restock') {
                        _showAddStockDialog(item, isRawMasalaSection);
                      } else if (value == 'edit') {
                        _navigateToEditStock(item, isRawMasalaSection);
                      } else if (value == 'delete') {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Delete Material'),
                            content: Text('Are you sure you want to delete $name?'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancel'),
                              ),
                              ElevatedButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryRed,
                                ),
                                child: const Text('Delete'),
                              ),
                            ],
                          ),
                        );

                        if (confirm == true) {
                          try {
                            final storage = const FlutterSecureStorage();
                            final token = await storage.read(key: 'jwt_token');
                            final materialId = item['_id'] ?? item['id'];
                            final res = await http.delete(
                              Uri.parse('${ApiConfig.baseUrl}/inventory/raw-materials/$materialId'),
                              headers: {
                                'Content-Type': 'application/json',
                                if (token != null) 'Authorization': 'Bearer $token',
                              },
                            );
                            if (res.statusCode == 200) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Deleted $name successfully')),
                              );
                              _fetchInventory();
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Failed to delete: ${res.body}')),
                              );
                            }
                          } catch (e) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Error: $e')),
                            );
                          }
                        }
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'restock',
                        child: Row(
                          children: [
                            Icon(Icons.add_shopping_cart, size: 20, color: Colors.blue),
                            SizedBox(width: 8),
                            Text('Restock'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit, size: 20, color: Colors.black87),
                            SizedBox(width: 8),
                            Text('Edit Details'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete, size: 20, color: Colors.red),
                            SizedBox(width: 8),
                            Text('Delete', style: TextStyle(color: Colors.red)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
