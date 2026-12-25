import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/models/manufacturing_batch.dart';
import '../../core/models/production_plan.dart';
import '../../core/models/inventory/raw_material.dart';
import '../../core/models/master_product.dart';
import '../../core/services/database_service.dart';
import '../../core/theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/permissions.dart';
import 'batch_detail_screen.dart';

class ManufacturingProcessScreen extends StatefulWidget {
  final String? initialTargetProductId;
  final List<dynamic>? prefilledIngredients;
  final String? planId;
  
  const ManufacturingProcessScreen({
    Key? key, 
    this.initialTargetProductId,
    this.prefilledIngredients,
    this.planId,
  }) : super(key: key);

  @override
  State<ManufacturingProcessScreen> createState() => _ManufacturingProcessScreenState();
}

class RawMaterialControllers {
  final TextEditingController name = TextEditingController();
  final TextEditingController qty = TextEditingController();
  final TextEditingController rate = TextEditingController();
  final TextEditingController amount = TextEditingController();
  final TextEditingController gst = TextEditingController();

  double unitPrice = 0.0;
  double availableStock = 0.0;
  String unit = 'kg';

  void calculateAmount() {
    final quantity = double.tryParse(qty.text.trim()) ?? 0.0;
    final r = double.tryParse(rate.text.trim()) ?? unitPrice;
    if (quantity > 0 && r > 0) {
      amount.text = (quantity * r).toStringAsFixed(2);
    } else if (quantity <= 0) {
      amount.clear();
    }
  }

  void dispose() {
    name.dispose();
    qty.dispose();
    rate.dispose();
    amount.dispose();
    gst.dispose();
  }
}

class OtherCostControllers {
  final TextEditingController name = TextEditingController();
  final TextEditingController amount = TextEditingController();

  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

class _ManufacturingProcessScreenState extends State<ManufacturingProcessScreen> {
  int _currentStep = 0;
  bool _isLoading = false;
  final ManufacturingBatch _batch = ManufacturingBatch();

  // Controllers for Step 2: Dedicated lists for Pure Spices and Raw Masalas
  final List<RawMaterialControllers> _pureMaterialsList = [];
  final List<RawMaterialControllers> _rawMasalasList = [];

  List<RawMaterialControllers> get _rawMaterialsList => [
    ..._pureMaterialsList,
    ..._rawMasalasList,
  ];

  // Controllers for Step 3: Grinding & Other Costs
  final _beforeGrindingController = TextEditingController();
  final _afterGrindingController = TextEditingController();
  final _grindingCostController = TextEditingController();
  final List<OtherCostControllers> _otherCostsList = [];

  List<ProductionPlan> _approvedPlans = [];
  bool _isLoadingPlans = false;
  double _selectedPlanSize = 0.0;
  MasterProduct? _selectedProduct;
  bool _isLoadingProducts = false;
  final TextEditingController _targetKgController = TextEditingController(text: '50.0');
  Map<String, dynamic>? _loadedRecipeData;
  
  @override
  void initState() {
    super.initState();

    final initialPure = RawMaterialControllers();
    _attachListeners(initialPure);
    _pureMaterialsList.add(initialPure);

    _fetchApprovedPlans();
    
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final db = Provider.of<DatabaseService>(context, listen: false);
      setState(() => _isLoadingProducts = true);
      await Future.wait([
        db.fetchRawMaterials(),
        db.fetchMasterProducts(),
      ]);
      setState(() => _isLoadingProducts = false);

      if (widget.planId != null) {
        _onPlanSelected(widget.planId!);
      } else if (widget.initialTargetProductId != null) {
        final matches = db.masterProducts.where((p) => p.id == widget.initialTargetProductId).toList();
        if (matches.isNotEmpty) {
          _onProductSelected(matches.first);
        } else {
          _batch.targetProductId = widget.initialTargetProductId;
        }
      }
    });
    
    if (widget.prefilledIngredients != null && widget.prefilledIngredients!.isNotEmpty) {
      _pureMaterialsList.clear();
      _rawMasalasList.clear();
      for (var ingredient in widget.prefilledIngredients!) {
        final controllers = RawMaterialControllers();
        controllers.name.text = ingredient['rawMaterialName'] ?? '';
        controllers.qty.text = (ingredient['requiredQty'] as num?)?.toStringAsFixed(2) ?? '';
        _attachListeners(controllers);
        _pureMaterialsList.add(controllers);
      }
    }
    
    // Listeners for auto calculations
    _beforeGrindingController.addListener(_updateBatch);
    _afterGrindingController.addListener(_updateBatch);
    _grindingCostController.addListener(_updateBatch);
  }

  void _attachListeners(RawMaterialControllers ctrl) {
    ctrl.amount.addListener(_updateBatchCost);
    ctrl.gst.addListener(_updateBatchCost);
    ctrl.rate.addListener(() {
      final r = double.tryParse(ctrl.rate.text.trim()) ?? 0.0;
      if (r > 0) {
        ctrl.unitPrice = r;
      }
      ctrl.calculateAmount();
      _updateBatchCost();
    });
    ctrl.name.addListener(() {
      _lookupMaterialPrice(ctrl);
      _updateBatchCost();
    });
    ctrl.qty.addListener(() {
      _lookupMaterialPrice(ctrl);
      ctrl.calculateAmount();
      _updateBatchCost();
    });
  }

  void _lookupMaterialPrice(RawMaterialControllers ctrl) {
    if (ctrl.name.text.trim().isEmpty) return;
    final db = Provider.of<DatabaseService>(context, listen: false);
    final matches = db.rawMaterials.where((r) => r.name.toLowerCase().trim() == ctrl.name.text.toLowerCase().trim()).toList();
    if (matches.isNotEmpty) {
      final rm = matches.first;
      double price = rm.costPerUnit;
      if (price <= 0 && rm.currentStock > 0 && rm.totalCost > 0) {
        price = rm.totalCost / rm.currentStock;
      }
      if (price > 0) {
        ctrl.unitPrice = price;
        ctrl.rate.text = price.toStringAsFixed(2);
      }
      ctrl.availableStock = rm.currentStock;
      ctrl.unit = rm.unit;
      if (ctrl.gst.text.isEmpty && rm.gst != null) {
        ctrl.gst.text = rm.gst.toString();
      }
      ctrl.calculateAmount();
    }
  }

  void _addPureMaterial() {
    setState(() {
      final ctrl = RawMaterialControllers();
      _attachListeners(ctrl);
      _pureMaterialsList.add(ctrl);
    });
  }

  void _removePureMaterial(int index) {
    setState(() {
      _pureMaterialsList[index].dispose();
      _pureMaterialsList.removeAt(index);
      _updateBatchCost();
    });
  }

  void _addRawMasala() {
    setState(() {
      final ctrl = RawMaterialControllers();
      _attachListeners(ctrl);
      _rawMasalasList.add(ctrl);
    });
  }

  void _removeRawMasala(int index) {
    setState(() {
      _rawMasalasList[index].dispose();
      _rawMasalasList.removeAt(index);
      _updateBatchCost();
    });
  }

  void _resetMaterialLists() {
    for (var c in _pureMaterialsList) { c.dispose(); }
    for (var c in _rawMasalasList) { c.dispose(); }
    _pureMaterialsList.clear();
    _rawMasalasList.clear();
  }

  Future<void> _fetchApprovedPlans() async {
    setState(() => _isLoadingPlans = true);
    final db = Provider.of<DatabaseService>(context, listen: false);
    final plans = await db.fetchProductionPlans();
    setState(() {
      _approvedPlans = plans.where((p) => p.status == 'APPROVED' || p.status == 'MATERIALS_ISSUED').toList();
      _isLoadingPlans = false;
    });
  }

  Future<void> _onPlanSelected(String planId) async {
    setState(() => _isLoading = true);
    final db = Provider.of<DatabaseService>(context, listen: false);
    final recipeData = await db.fetchPlanRecipe(planId);
    
    if (recipeData != null) {
      setState(() {
        _batch.targetProductId = recipeData['masterProductId'];
        _batch.targetProductName = recipeData['masterProductName'];
        _batch.planNumber = recipeData['planNumber'];
        _batch.productionPlanId = planId;
        _selectedPlanSize = (recipeData['plannedBatchSize'] as num?)?.toDouble() ?? 0.0;
        if (_selectedPlanSize == 0.0) {
          final matchedPlan = _approvedPlans.where((p) => p.id == planId).toList();
          if (matchedPlan.isNotEmpty) {
            _selectedPlanSize = matchedPlan.first.plannedBatchSize;
          }
        }
        
        final matchedProducts = db.masterProducts.where((p) => p.id == _batch.targetProductId).toList();
        if (matchedProducts.isNotEmpty) {
          _selectedProduct = matchedProducts.first;
        } else if (_batch.targetProductName != null) {
          _selectedProduct = MasterProduct(id: _batch.targetProductId ?? '', name: _batch.targetProductName!);
        }
        
        // Clear existing and add clean pure material entry
        _resetMaterialLists();
        _addPureMaterial();
        _updateBatchCost();
      });
    }
    setState(() => _isLoading = false);
  }

  void _onProductSelected(MasterProduct product) {
    setState(() {
      _selectedProduct = product;
      _batch.targetProductId = product.id;
      _batch.targetProductName = product.name;
      _batch.productionPlanId = null;
      _batch.planNumber = null;
      _resetMaterialLists();
      _addPureMaterial();
      _updateBatchCost();
    });
  }

  void _addIngredientForm() {
    _addPureMaterial();
  }

  void _removeIngredientForm(int index) {
    if (index < _pureMaterialsList.length) {
      _removePureMaterial(index);
    } else {
      _removeRawMasala(index - _pureMaterialsList.length);
    }
  }

  void _updateBatchCost() {
    setState(() {
      _batch.rawMaterials.clear();
      for (var controllers in _rawMaterialsList) {
        if (controllers.name.text.isNotEmpty || controllers.qty.text.isNotEmpty) {
          _batch.rawMaterials.add(RawMaterialItem(
            name: controllers.name.text,
            quantity: double.tryParse(controllers.qty.text) ?? 0,
            amount: double.tryParse(controllers.amount.text),
            gstPercentage: double.tryParse(controllers.gst.text),
          ));
        }
      }
    });
  }

  void _updateBatch() {
    setState(() {
      _batch.weightBeforeDrying = null;
      _batch.weightAfterDrying = null;
      _batch.dryingCost = 0.0;
      
      _batch.weightBeforeGrinding = double.tryParse(_beforeGrindingController.text);
      _batch.weightAfterGrinding = double.tryParse(_afterGrindingController.text);
      
      _batch.grindingCost = double.tryParse(_grindingCostController.text) ?? 0.0;
      
      _batch.otherCosts.clear();
      for (var ctrl in _otherCostsList) {
        if (ctrl.name.text.isNotEmpty && ctrl.amount.text.isNotEmpty) {
          _batch.otherCosts.add({
            'name': ctrl.name.text,
            'amount': double.tryParse(ctrl.amount.text) ?? 0.0,
          });
        }
      }
    });
  }

  @override
  void dispose() {
    for (var controllers in _rawMaterialsList) {
      controllers.dispose();
    }
    _beforeGrindingController.dispose();
    _afterGrindingController.dispose();
    _grindingCostController.dispose();
    _targetKgController.dispose();
    for (var ctrl in _otherCostsList) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _submitBatch() async {
    final db = Provider.of<DatabaseService>(context, listen: false);
    
    // Validate final checks
    if (_batch.targetProductId == null || _batch.finalOutputWeight <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invalid Batch Data')));
      return;
    }

    setState(() => _isLoading = true);

    // Set creator details
    _batch.createdById = db.currentUserProfile?.id;
    _batch.createdByName = db.currentUserProfile?.name ?? db.currentUserProfile?.username;

    // Submit to database
    final success = await db.submitManufacturingBatch(_batch);
    
    if (mounted) {
      setState(() => _isLoading = false);
      
      if (success) {
        if (_batch.productionPlanId != null) {
          // Update the plan status to QC_PENDING so it disappears from the pending queue
          await db.updateProductionPlan(_batch.productionPlanId!, {'status': 'QC_PENDING'});
        }

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Batch Process Saved. Awaiting Inventory Approval.'))
        );
        
        // Reset form
        setState(() {
          _currentStep = 0;
          _resetMaterialLists();
          _addPureMaterial();
          _batch.rawMaterials.clear();
          _beforeGrindingController.clear();
          _afterGrindingController.clear();
          _grindingCostController.clear();
          for (var ctrl in _otherCostsList) {
            ctrl.dispose();
          }
          _otherCostsList.clear();
          _batch.otherCosts.clear();
          _selectedProduct = null;
          _targetKgController.text = '50.0';
          _loadedRecipeData = null;
          _batch.targetProductId = null;
          _batch.targetProductName = null;
          _batch.planNumber = null;
          _batch.productionPlanId = null;
        });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to submit batch process'))
        );
      }
    }
  }

  Future<void> _openProductSearchPicker(
    BuildContext context,
    List<MasterProduct> allProducts,
  ) async {
    String searchQuery = '';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            final liveProducts = Provider.of<DatabaseService>(modalContext).masterProducts;
            final sourceList = liveProducts.isNotEmpty ? liveProducts : allProducts;
            final displayList = sourceList.where((p) {
              if (searchQuery.trim().isEmpty) return true;
              return p.name.toLowerCase().contains(searchQuery.toLowerCase().trim());
            }).toList()
              ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(modalContext).viewInsets.bottom,
                top: 16,
                left: 16,
                right: 16,
              ),
              child: SizedBox(
                height: MediaQuery.of(modalContext).size.height * 0.75,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: Colors.red.shade100,
                          child: Icon(Icons.soup_kitchen, color: Colors.red.shade800),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Select Product to Manufacture',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                  color: Colors.red.shade900,
                                ),
                              ),
                              Text(
                                'Tap or type to search products',
                                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Search input bar
                    TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'Search product (e.g. Chicken 65, Garam Masala)...',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  setModalState(() {
                                    searchQuery = '';
                                  });
                                },
                              )
                            : null,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      onChanged: (val) {
                        setModalState(() {
                          searchQuery = val;
                        });
                      },
                    ),
                    const SizedBox(height: 12),

                    // Results
                    Expanded(
                      child: displayList.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.search_off, size: 48, color: Colors.grey.shade400),
                                  const SizedBox(height: 8),
                                  Text(
                                    searchQuery.isEmpty
                                        ? 'No products available'
                                        : 'No products match "$searchQuery"',
                                    style: TextStyle(color: Colors.grey.shade600),
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              itemCount: displayList.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (context, idx) {
                                final p = displayList[idx];
                                final isSelected = _selectedProduct?.id == p.id;
                                final dbModal = Provider.of<DatabaseService>(modalContext, listen: false);
                                double packedKg = 0.0;
                                for (final v in dbModal.products.where((pr) => pr.masterProductId == p.id)) {
                                  final lower = v.packSize.toLowerCase().trim();
                                  double unitKg = 0.0;
                                  if (lower.contains('50') && (lower.contains('1kg') || lower.contains('1 kg'))) {
                                    unitKg = 1.0;
                                  } else {
                                    final kgM = RegExp(r'([0-9.]+)\s*kg').firstMatch(lower);
                                    if (kgM != null) {
                                      unitKg = double.tryParse(kgM.group(1) ?? '') ?? 0.0;
                                    } else {
                                      final gM = RegExp(r'([0-9.]+)\s*(?:grams|gram|gm|g)').firstMatch(lower);
                                      if (gM != null) {
                                        unitKg = (double.tryParse(gM.group(1) ?? '') ?? 0.0) / 1000.0;
                                      }
                                    }
                                  }
                                  packedKg += v.remainingStock * unitKg;
                                }

                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  leading: CircleAvatar(
                                    radius: 18,
                                    backgroundColor: isSelected ? Colors.red.shade100 : Colors.grey.shade100,
                                    child: Icon(
                                      Icons.inventory_2_outlined,
                                      size: 18,
                                      color: isSelected ? Colors.red.shade800 : Colors.grey.shade700,
                                    ),
                                  ),
                                  title: Text(
                                    p.name,
                                    style: TextStyle(
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                      fontSize: 15,
                                      color: isSelected ? Colors.red.shade900 : Colors.black87,
                                    ),
                                  ),
                                  subtitle: Text(
                                    packedKg > 0
                                        ? 'Bulk: ${p.totalStockKg.toStringAsFixed(1)} kg • Packed: ${packedKg.toStringAsFixed(1)} kg'
                                        : 'Warehouse Bulk Stock: ${p.totalStockKg.toStringAsFixed(1)} kg',
                                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                                  ),
                                  trailing: isSelected
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: Colors.green.shade50,
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(color: Colors.green.shade300),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.check, size: 14, color: Colors.green.shade700),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Selected',
                                                style: TextStyle(
                                                  color: Colors.green.shade800,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      : const Icon(Icons.chevron_right, color: Colors.grey),
                                  onTap: () {
                                    _onProductSelected(p);
                                    Navigator.pop(ctx);
                                  },
                                );
                              },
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

  Future<void> _openMaterialSearchPicker(
    BuildContext context,
    RawMaterialControllers controllers,
    bool isRawMasalaSection,
    List<RawMaterial> allMaterials,
  ) async {
    final filteredCategoryMaterials = allMaterials.where((rm) {
      return isRawMasalaSection ? rm.isRawMasala : !rm.isRawMasala;
    }).toList();

    String searchQuery = '';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            final displayList = filteredCategoryMaterials.where((rm) {
              if (searchQuery.trim().isEmpty) return true;
              return rm.name.toLowerCase().contains(searchQuery.toLowerCase().trim());
            }).toList();

            final themeColor = isRawMasalaSection ? Colors.deepOrange.shade800 : Colors.green.shade800;

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(modalContext).viewInsets.bottom,
                top: 16,
                left: 16,
                right: 16,
              ),
              child: SizedBox(
                height: MediaQuery.of(modalContext).size.height * 0.75,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: isRawMasalaSection ? Colors.orange.shade100 : Colors.green.shade100,
                          child: Icon(
                            isRawMasalaSection ? Icons.blender : Icons.eco,
                            color: themeColor,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isRawMasalaSection
                                    ? 'Select Raw Masala Powder'
                                    : 'Select Pure Raw Material',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                  color: themeColor,
                                ),
                              ),
                              Text(
                                isRawMasalaSection
                                    ? 'Ground powders & intermediate blends'
                                    : 'Whole unprocessed spices & base commodities',
                                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Search input bar
                    TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: isRawMasalaSection
                            ? 'Search raw masala (e.g. Pepper Powder)...'
                            : 'Search pure spice (e.g. Cardamom, Black Pepper)...',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  setModalState(() {
                                    searchQuery = '';
                                  });
                                },
                              )
                            : null,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      onChanged: (val) {
                        setModalState(() {
                          searchQuery = val;
                        });
                      },
                    ),
                    const SizedBox(height: 12),

                    // Results
                    Expanded(
                      child: displayList.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.search_off, size: 48, color: Colors.grey.shade400),
                                  const SizedBox(height: 8),
                                  Text(
                                    searchQuery.isEmpty
                                        ? 'No materials available in this section'
                                        : 'No materials match "$searchQuery"',
                                    style: TextStyle(color: Colors.grey.shade600),
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              itemCount: displayList.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (context, idx) {
                                final rm = displayList[idx];
                                final isLowStock = rm.currentStock < 5.0;

                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  leading: CircleAvatar(
                                    radius: 18,
                                    backgroundColor: isLowStock ? Colors.red.shade50 : Colors.grey.shade100,
                                    child: Icon(
                                      isRawMasalaSection ? Icons.blender_outlined : Icons.eco_outlined,
                                      size: 18,
                                      color: isLowStock ? Colors.red : themeColor,
                                    ),
                                  ),
                                  title: Text(
                                    rm.name,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                  ),
                                  subtitle: Text(
                                    rm.costPerUnit > 0
                                        ? 'Rate: ₹${rm.costPerUnit.toStringAsFixed(2)} / ${rm.unit}'
                                        : 'Rate: Not Set',
                                    style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                                  ),
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: isLowStock ? Colors.red.shade50 : Colors.green.shade50,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isLowStock ? Colors.red.shade200 : Colors.green.shade200,
                                      ),
                                    ),
                                    child: Text(
                                      '${rm.currentStock.toStringAsFixed(1)} ${rm.unit}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: isLowStock ? Colors.red.shade800 : Colors.green.shade800,
                                      ),
                                    ),
                                  ),
                                  onTap: () {
                                    setState(() {
                                      controllers.name.text = rm.name;
                                      double effectiveRate = rm.costPerUnit;
                                      if (effectiveRate <= 0 && rm.currentStock > 0 && rm.totalCost > 0) {
                                        effectiveRate = rm.totalCost / rm.currentStock;
                                      }
                                      controllers.unitPrice = effectiveRate;
                                      controllers.rate.text = effectiveRate > 0 ? effectiveRate.toStringAsFixed(2) : '';
                                      controllers.availableStock = rm.currentStock;
                                      controllers.unit = rm.unit;
                                      controllers.gst.text = (rm.gst ?? 0.0).toString();
                                      controllers.calculateAmount();
                                      _updateBatchCost();
                                    });
                                    Navigator.pop(ctx);
                                  },
                                );
                              },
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

  Widget _buildIngredientCard({
    required BuildContext context,
    required RawMaterialControllers controllers,
    required int index,
    required bool isRawMasala,
    required VoidCallback onRemove,
    required List<RawMaterial> allMaterials,
  }) {
    final themeColor = isRawMasala ? Colors.deepOrange.shade800 : Colors.green.shade800;
    final qty = double.tryParse(controllers.qty.text.trim()) ?? 0.0;
    final hasOverStock = controllers.availableStock > 0 && qty > controllers.availableStock;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: hasOverStock ? Colors.red.shade300 : Colors.grey.shade300,
          width: hasOverStock ? 1.5 : 1.0,
        ),
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header of card: Item #, Material Name button, Remove button
          Row(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: isRawMasala ? Colors.orange.shade100 : Colors.green.shade100,
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: themeColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  onTap: () => _openMaterialSearchPicker(context, controllers, isRawMasala, allMaterials),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: controllers.name.text.isEmpty ? Colors.grey.shade400 : themeColor,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      color: controllers.name.text.isEmpty ? Colors.grey.shade50 : Colors.white,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            controllers.name.text.isEmpty
                                ? (isRawMasala
                                    ? 'Tap to search raw masala powder...'
                                    : 'Tap to search pure raw material...')
                                : controllers.name.text,
                            style: TextStyle(
                              fontWeight: controllers.name.text.isEmpty ? FontWeight.normal : FontWeight.bold,
                              fontSize: 14,
                              color: controllers.name.text.isEmpty ? Colors.grey.shade600 : Colors.black87,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Icon(
                          Icons.arrow_drop_down,
                          color: themeColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.red, size: 20),
                padding: const EdgeInsets.only(left: 8),
                constraints: const BoxConstraints(),
                onPressed: onRemove,
              ),
            ],
          ),

          // Stock and rate badge if selected
          if (controllers.name.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: hasOverStock ? Colors.red.shade50 : Colors.blueGrey.shade50,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: hasOverStock ? Colors.red.shade300 : Colors.blueGrey.shade200,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Available Stock: ${controllers.availableStock.toStringAsFixed(1)} ${controllers.unit}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: hasOverStock ? Colors.red.shade900 : Colors.blueGrey.shade800,
                    ),
                  ),
                  Text(
                    controllers.unitPrice > 0
                        ? 'Rate: ₹${controllers.unitPrice.toStringAsFixed(2)} / ${controllers.unit}'
                        : 'Rate: Not Set',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: controllers.unitPrice > 0 ? themeColor : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            if (hasOverStock) ...[
              const SizedBox(height: 4),
              Text(
                'Warning: Required quantity exceeds current warehouse stock!',
                style: TextStyle(color: Colors.red.shade800, fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ],
          ],

          const SizedBox(height: 12),

          // Row 1: Quantity (kg) & Inventory Rate (₹/kg)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Quantity Input
              Expanded(
                flex: 5,
                child: TextFormField(
                  controller: controllers.qty,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Quantity (${controllers.unit})',
                    hintText: 'e.g. 10.0',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    prefixIcon: const Icon(Icons.scale_outlined, size: 20),
                    suffixText: controllers.unit,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  ),
                  onChanged: (val) {
                    controllers.calculateAmount();
                    _updateBatchCost();
                  },
                ),
              ),
              const SizedBox(width: 10),
              // Rate Input (Pre-filled from Raw Material Inventory)
              Expanded(
                flex: 5,
                child: TextFormField(
                  controller: controllers.rate,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Rate (₹/${controllers.unit})',
                    hintText: '0.00',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    prefixIcon: const Icon(Icons.sell_outlined, size: 18),
                    helperText: controllers.unitPrice > 0 ? 'From Inventory' : 'Enter rate',
                    helperStyle: TextStyle(
                      color: controllers.unitPrice > 0 ? Colors.teal.shade700 : Colors.orange.shade800,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  ),
                  onChanged: (val) {
                    final r = double.tryParse(val.trim()) ?? 0.0;
                    controllers.unitPrice = r;
                    controllers.calculateAmount();
                    _updateBatchCost();
                  },
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Row 2: Total Amount (₹) & GST %
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Total Amount (₹)
              Expanded(
                flex: 6,
                child: TextFormField(
                  controller: controllers.amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Colors.green.shade900,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Total Price (₹)',
                    hintText: '0.00',
                    filled: true,
                    fillColor: Colors.green.shade50.withValues(alpha: 0.5),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: Colors.green.shade300),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: Colors.green.shade300),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: Colors.green.shade700, width: 1.5),
                    ),
                    prefixIcon: Icon(Icons.currency_rupee, size: 18, color: Colors.green.shade800),
                    helperText: 'Auto: Qty × Rate',
                    helperStyle: TextStyle(color: Colors.green.shade800, fontSize: 10, fontWeight: FontWeight.w600),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  ),
                  onChanged: (val) {
                    _updateBatchCost();
                  },
                ),
              ),
              const SizedBox(width: 10),
              // GST %
              Expanded(
                flex: 4,
                child: TextFormField(
                  controller: controllers.gst,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'GST %',
                    hintText: '0',
                    suffixText: '%',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  ),
                  onChanged: (val) {
                    _updateBatchCost();
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStepCard({required Widget child}) {
    return Card(
      elevation: 2,
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = Provider.of<DatabaseService>(context);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Manufacturing Process'),
          elevation: 0,
          bottom: const TabBar(
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'New Batch', icon: Icon(Icons.add_circle_outline)),
              Tab(text: 'Stock Approval', icon: Icon(Icons.check_circle_outline)),
            ],
          ),
        ),
        body: ResponsiveContainer(
          maxWidth: 1050,
          child: TabBarView(
            children: [
              _buildNewBatchTab(db),
              const _MonthlyBatchList(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNewBatchTab(DatabaseService db) {
    return Stack(
      children: [
          Stepper(
            type: StepperType.vertical,
            currentStep: _currentStep,
            controlsBuilder: (context, details) {
              final isLastStep = _currentStep == 3;
              return Padding(
                padding: const EdgeInsets.only(top: 16.0),
                child: Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: details.onStepContinue,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          backgroundColor: Theme.of(context).primaryColor,
                          foregroundColor: Colors.white,
                        ),
                        child: Text(isLastStep ? 'Confirm & Process' : 'Continue'),
                      ),
                    ),
                    if (_currentStep > 0) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: details.onStepCancel,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: const Text('Previous'),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
            onStepContinue: () {
              if (_currentStep == 0) {
                 if (_batch.targetProductId == null || _batch.targetProductId!.isEmpty) {
                   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please select a product to manufacture')));
                   return;
                 }
                 final targetKg = double.tryParse(_targetKgController.text.trim()) ?? 0.0;
                 if (targetKg <= 0) {
                   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter target manufacturing quantity (kg)')));
                   return;
                 }
                 _selectedPlanSize = targetKg;
              }
              if (_currentStep == 1) {
                if (_batch.rawMaterials.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please add at least one raw material.')));
                  return;
                }
                for (var item in _batch.rawMaterials) {
                  if (item.name.isEmpty || item.quantity <= 0) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please select material and enter valid quantity for all items.')));
                    return;
                  }
                  
                  final rmDocs = db.rawMaterials.where((r) => r.name == item.name);
                  if (rmDocs.isEmpty) {
                     ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${item.name} not found in inventory.')));
                     return;
                  }
                  final rmDoc = rmDocs.first;
                  final double stock = rmDoc.currentStock;
                  if (item.quantity > stock) {
                     ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Not enough stock for ${item.name}. Available: $stock kg')));
                     return;
                  }
                }

                // Informational check on total raw materials weight
                final totalRawWeight = _batch.totalRawMaterialQuantity;
                if (_selectedPlanSize > 0) {
                  final diff = (totalRawWeight - _selectedPlanSize).abs();
                  if (diff > (_selectedPlanSize * 0.25)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Notice: Total raw materials (${totalRawWeight.toStringAsFixed(2)} kg) differs from target output (${_selectedPlanSize.toStringAsFixed(2)} kg).',
                        ),
                        backgroundColor: Colors.orange.shade800,
                        duration: const Duration(seconds: 3),
                      ),
                    );
                  }
                }

                // Backward compatibility just in case
                _batch.rawMaterialName = _batch.rawMaterials.map((e) => e.name).join(', ');
                _batch.rawMaterialQuantity = _batch.totalRawMaterialQuantity;
                
                // Directly set the Weight Before Grinding from the total raw materials
                _beforeGrindingController.text = _batch.totalRawMaterialQuantity.toStringAsFixed(2);
                _batch.weightBeforeGrinding = _batch.totalRawMaterialQuantity;
              }
              if (_currentStep == 2) {
                 final before = double.tryParse(_beforeGrindingController.text) ?? 0;
                 final after = double.tryParse(_afterGrindingController.text) ?? 0;
                 if (after > before || after <= 0) {
                   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invalid grinding weight. After weight must be > 0 and <= Before weight.')));
                   return;
                 }
              }

              if (_currentStep < 3) {
                setState(() {
                  _currentStep += 1;
                });
              } else {
                _submitBatch();
              }
            },
            onStepCancel: () {
              if (_currentStep > 0) {
                setState(() {
                  _currentStep -= 1;
                });
              }
            },
            steps: [
              // Step 1: Select Product to Manufacture
              Step(
                title: const Text('1. Product to Manufacture', style: TextStyle(fontWeight: FontWeight.bold)),
                isActive: _currentStep >= 0,
                state: _currentStep > 0 ? StepState.complete : StepState.indexed,
                content: _buildStepCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Select Product to Manufacture',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Choose or type to search the product you want to produce.',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                      const SizedBox(height: 12),

                      // Interactive Search & Select Box
                      InkWell(
                        onTap: () => _openProductSearchPicker(context, db.masterProducts),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: _selectedProduct != null ? Colors.red.shade50.withOpacity(0.5) : Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _selectedProduct != null ? Colors.red.shade400 : Colors.grey.shade400,
                              width: _selectedProduct != null ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: _selectedProduct != null ? Colors.red.shade100 : Colors.grey.shade200,
                                child: Icon(
                                  Icons.soup_kitchen,
                                  color: _selectedProduct != null ? Colors.red.shade800 : Colors.grey.shade600,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _selectedProduct?.name ?? 'Tap to select or type to search product...',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: _selectedProduct != null ? FontWeight.bold : FontWeight.normal,
                                        color: _selectedProduct != null ? Colors.black87 : Colors.grey.shade600,
                                      ),
                                    ),
                                    if (_selectedProduct != null) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        'Warehouse Stock: ${_selectedProduct!.totalStockKg.toStringAsFixed(1)} kg',
                                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.grey.shade300),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _selectedProduct != null ? Icons.swap_horiz : Icons.search,
                                      size: 16,
                                      color: Theme.of(context).primaryColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _selectedProduct != null ? 'Change' : 'Search',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context).primaryColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 18),
                      Text(
                        'Target Manufacturing Quantity',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Enter the target batch quantity (kg) you plan to produce.',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _targetKgController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Quantity to Produce (kg)',
                          hintText: 'e.g. 50, 100',
                          prefixIcon: const Icon(Icons.scale_rounded, color: Colors.red),
                          suffixText: 'kg',
                          suffixStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black87),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                        onChanged: (val) {
                          final kg = double.tryParse(val.trim()) ?? 0.0;
                          _selectedPlanSize = kg;
                        },
                      ),
                    ],
                  ),
                ),
              ),

              // Step 2: Enter Raw Material (Distinguished into Pure Raw Materials and Raw Masala Powders)
              Step(
                title: const Text('2. Raw Materials', style: TextStyle(fontWeight: FontWeight.bold)),
                isActive: _currentStep >= 1,
                state: _currentStep > 1 ? StepState.complete : StepState.indexed,
                content: _buildStepCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ==================== SECTION 1: PURE RAW MATERIALS ====================
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.green.shade200),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: Colors.green.shade700,
                              child: const Icon(Icons.eco, color: Colors.white, size: 18),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '1. Pure Raw Materials',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: Colors.green,
                                    ),
                                  ),
                                  Text(
                                    'Whole spices (Black Pepper, Cardamom, Cloves, etc.)',
                                    style: TextStyle(fontSize: 11, color: Colors.black87),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (_pureMaterialsList.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Text(
                              'No pure raw materials added yet. Tap below to add whole spices.',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                            ),
                          ),
                        ),

                      ...List.generate(_pureMaterialsList.length, (idx) {
                        return _buildIngredientCard(
                          context: context,
                          controllers: _pureMaterialsList[idx],
                          index: idx,
                          isRawMasala: false,
                          onRemove: () => _removePureMaterial(idx),
                          allMaterials: db.rawMaterials,
                        );
                      }),

                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: _addPureMaterial,
                          icon: const Icon(Icons.add_circle_outline, color: Colors.green),
                          label: const Text(
                            'Add More Pure Raw Material',
                            style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: Colors.green.shade400),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),
                      const Divider(thickness: 1.5),
                      const SizedBox(height: 12),

                      // ==================== SECTION 2: RAW MASALA POWDERS ====================
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.orange.shade200),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: Colors.deepOrange.shade700,
                              child: const Icon(Icons.blender, color: Colors.white, size: 18),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '2. Raw Masala Powders',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: Colors.deepOrange,
                                    ),
                                  ),
                                  Text(
                                    'Ground spices & blends (Chilli Powder, Pepper Powder, etc.)',
                                    style: TextStyle(fontSize: 11, color: Colors.black87),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (_rawMasalasList.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.info_outline, size: 18, color: Colors.grey.shade600),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'No raw masala powders added yet. Tap below to add powders if needed for this batch.',
                                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      ...List.generate(_rawMasalasList.length, (idx) {
                        return _buildIngredientCard(
                          context: context,
                          controllers: _rawMasalasList[idx],
                          index: idx,
                          isRawMasala: true,
                          onRemove: () => _removeRawMasala(idx),
                          allMaterials: db.rawMaterials,
                        );
                      }),

                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: _addRawMasala,
                          icon: const Icon(Icons.add_circle_outline, color: Colors.deepOrange),
                          label: const Text(
                            'Add More Raw Masala Powder',
                            style: TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.bold),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: Colors.deepOrange.shade400),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      // Combined Batch Raw Materials Summary
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Colors.blueGrey.shade900, Colors.grey.shade900],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Total Batch Raw Materials:',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  '${_batch.totalRawMaterialQuantity.toStringAsFixed(2)} kg',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 17,
                                  ),
                                ),
                              ],
                            ),
                            if (_batch.totalCost > 0) ...[
                              const Divider(color: Colors.white24, height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Total Ingredients Cost (incl. GST):',
                                    style: TextStyle(color: Colors.white70, fontSize: 13),
                                  ),
                                  Text(
                                    '₹${_batch.totalCost.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      color: Colors.greenAccent,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Step 3: Grinding Process & Optional Other Costs
              Step(
                title: const Text('3. Grinding & Processing Costs', style: TextStyle(fontWeight: FontWeight.bold)),
                isActive: _currentStep >= 2,
                state: _currentStep > 2 ? StepState.complete : StepState.indexed,
                content: _buildStepCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Grinding Weights & Cost',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.blueGrey.shade900,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _beforeGrindingController,
                        decoration: const InputDecoration(
                          labelText: 'Weight Before Grinding (kg)', 
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.monitor_weight_outlined),
                          helperText: 'Auto-set from total raw materials',
                        ),
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _afterGrindingController,
                        decoration: const InputDecoration(
                          labelText: 'Weight After Grinding (kg)', 
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.scale_rounded),
                        ),
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _grindingCostController,
                        decoration: const InputDecoration(
                          labelText: 'Grinding Process Cost (₹)', 
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.currency_rupee),
                        ),
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.green.shade200),
                        ),
                        width: double.infinity,
                        child: Row(
                          children: [
                            const Icon(Icons.recycling, color: Colors.green),
                            const SizedBox(width: 8),
                            Text('Grinding Loss: ${_batch.grindingLoss.toStringAsFixed(2)} kg', 
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),
                      const Divider(thickness: 1.5),
                      const SizedBox(height: 12),

                      // Optional Other Costs Section inside Grinding
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Other Costs',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: Colors.blueGrey.shade900,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.blueGrey.shade100,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Text(
                                        'Optional',
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.blueGrey),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Electricity, labor, packing, etc.',
                                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () {
                              setState(() {
                                _otherCostsList.add(OtherCostControllers());
                              });
                            },
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Add Cost'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      if (_otherCostsList.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Text(
                            'No other costs added. You can proceed without adding other costs.',
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontStyle: FontStyle.italic),
                          ),
                        ),

                      ..._otherCostsList.asMap().entries.map((entry) {
                        int index = entry.key;
                        OtherCostControllers controllers = entry.value;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8.0),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 5,
                                child: TextFormField(
                                  controller: controllers.name,
                                  decoration: InputDecoration(
                                    labelText: 'Cost Name',
                                    hintText: 'e.g. Labor',
                                    isDense: true,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  ),
                                  onChanged: (_) => _updateBatch(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 4,
                                child: TextFormField(
                                  controller: controllers.amount,
                                  decoration: InputDecoration(
                                    labelText: 'Amount (₹)',
                                    hintText: '0.00',
                                    isDense: true,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  ),
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  onChanged: (_) => _updateBatch(),
                                ),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                icon: const Icon(Icons.close, color: Colors.red, size: 20),
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(4),
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  setState(() {
                                    _otherCostsList[index].dispose();
                                    _otherCostsList.removeAt(index);
                                    _updateBatch();
                                  });
                                },
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),

              // Step 4: Complete Report
              Step(
                title: const Text('4. Complete Report', style: TextStyle(fontWeight: FontWeight.bold)),
                isActive: _currentStep >= 3,
                content: Column(
                  children: [
                    // Report Card
                    Card(
                      color: Colors.purple.shade50,
                      elevation: 4,
                      shadowColor: Colors.purple.shade100,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(color: Colors.purple.shade300, width: 1.5),
                        borderRadius: BorderRadius.circular(12)
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.summarize, color: Colors.purple.shade700),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Manufacturing Summary',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: Colors.purple.shade800),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 32),
                        _buildReportRow('Target Product', _batch.targetProductName ?? 'N/A', isBold: true),
                        const SizedBox(height: 12),
                        
                        const Text('Financials & Cost Breakdown', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
                        const SizedBox(height: 8),
                        ..._batch.rawMaterials.map((item) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4.0),
                            child: _buildReportRow('Raw Mat: ${item.name}', '₹${item.totalCost.toStringAsFixed(2)}'),
                          );
                        }),
                        if (_batch.grindingCost > 0)
                          _buildReportRow('Grinding Process Cost', '₹${_batch.grindingCost.toStringAsFixed(2)}'),
                        ..._batch.otherCosts.map((cost) {
                          return _buildReportRow('Other: ${cost['name']}', '₹${(cost['amount'] as num).toStringAsFixed(2)}');
                        }),
                        const Divider(height: 16),
                        _buildReportRow('Total Cost', '₹${_batch.totalCost.toStringAsFixed(2)}', isBold: true),
                        
                        const SizedBox(height: 16),
                        const Text('Processing Metrics', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
                        const SizedBox(height: 8),
                        _buildReportRow('Grinding Loss', '${_batch.grindingLoss.toStringAsFixed(2)} kg', color: Colors.green.shade800),
                        _buildReportRow('Total Loss', '${_batch.totalLoss.toStringAsFixed(2)} kg', color: Colors.red.shade700, isBold: true),
                        
                        const Divider(height: 32),
                        
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.purple.shade100)
                          ),
                          child: Column(
                            children: [
                              Text('Final Yield: ${_batch.finalOutputWeight} kg', 
                                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.purple.shade700)),
                              const SizedBox(height: 4),
                              Text('Yield Percentage: ${_batch.yieldPercentage.toStringAsFixed(2)}%', 
                                style: const TextStyle(fontSize: 16, color: Colors.black87)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text('(Confirm to update inventory)', 
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: Colors.black54, fontStyle: FontStyle.italic)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
          if (_isLoading)
            Container(
              color: Colors.black26,
              child: const Center(
                child: CircularProgressIndicator(),
              ),
            ),
        ],
      );
  }

  Widget _buildReportRow(String label, String value, {bool isBold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 14),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: color ?? Colors.black87,
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthlyBatchList extends StatefulWidget {
  const _MonthlyBatchList({Key? key}) : super(key: key);

  @override
  State<_MonthlyBatchList> createState() => _MonthlyBatchListState();
}

class _MonthlyBatchListState extends State<_MonthlyBatchList> {
  bool _isLoading = true;
  List<ManufacturingBatch> _batches = [];
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now();
    _loadBatches();
  }

  Future<void> _loadBatches() async {
    setState(() => _isLoading = true);
    final db = Provider.of<DatabaseService>(context, listen: false);
    final batches = await db.fetchMonthlyBatches(month: _selectedDate.month, year: _selectedDate.year);
    if (mounted) {
      setState(() {
        _batches = batches;
        _isLoading = false;
      });
    }
  }

  void _changeMonth(int offset) {
    setState(() {
      _selectedDate = DateTime(_selectedDate.year, _selectedDate.month + offset, 1);
    });
    _loadBatches();
  }

  @override
  Widget build(BuildContext context) {
    final db = Provider.of<DatabaseService>(context);
    final rupeeFormat = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

    return Column(
      children: [
        // Month Selector
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          color: Colors.white,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _changeMonth(-1),
              ),
              Text(
                DateFormat('MMMM yyyy').format(_selectedDate),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: _selectedDate.month == DateTime.now().month && _selectedDate.year == DateTime.now().year
                    ? null
                    : () => _changeMonth(1),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        
        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _batches.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.inventory_2_outlined, size: 64, color: Colors.grey.shade400),
                          const SizedBox(height: 16),
                          Text('No batches found for ${DateFormat('MMMM yyyy').format(_selectedDate)}',
                              style: TextStyle(color: Colors.grey.shade600)),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _batches.length,
                      itemBuilder: (context, index) {
                        final batch = _batches[index];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => BatchDetailScreen(batch: batch, dbService: db),
                                ),
                              ).then((_) => _loadBatches()); // Reload when coming back in case of delete
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          batch.targetProductName ?? 'Unknown Product',
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: AppColors.primaryGreen.withOpacity(0.1),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Text(
                                          batch.status ?? 'COMPLETED',
                                          style: const TextStyle(color: AppColors.primaryGreen, fontSize: 10, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Raw Material: ${batch.rawMaterials.isNotEmpty ? batch.rawMaterials.map((e) => e.name).join(', ') : batch.rawMaterialName} (${batch.totalRawMaterialQuantity} kg)',
                                    style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                                  ),
                                  const SizedBox(height: 4),
                                  if (batch.timestamp != null)
                                    Text(
                                      'Date: ${DateFormat('dd MMM yyyy, hh:mm a').format(batch.timestamp!)}',
                                      style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                                    ),
                                  const Divider(height: 24),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text('Final Yield', style: TextStyle(fontSize: 12, color: Colors.grey)),
                                          Text('${batch.finalOutputWeight} kg', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.purple.shade700)),
                                        ],
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text('Yield %', style: TextStyle(fontSize: 12, color: Colors.grey)),
                                          Text('${batch.yieldPercentage.toStringAsFixed(1)}%', style: const TextStyle(fontWeight: FontWeight.bold)),
                                        ],
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          const Text('Total Cost', style: TextStyle(fontSize: 12, color: Colors.grey)),
                                          Text(rupeeFormat.format(batch.totalCost), style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryRed)),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
