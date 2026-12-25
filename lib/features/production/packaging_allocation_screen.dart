import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/database_service.dart';
import '../../core/theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/models/product.dart';
import '../../core/models/product_category.dart';
import '../../core/models/inventory/finished_goods_batch.dart';

class PackagingAllocationScreen extends StatefulWidget {
  final FinishedGoodsBatch batch;

  const PackagingAllocationScreen({Key? key, required this.batch}) : super(key: key);

  @override
  State<PackagingAllocationScreen> createState() => _PackagingAllocationScreenState();
}

class _PackagingAllocationScreenState extends State<PackagingAllocationScreen> {
  List<Product> _products = [];
  List<dynamic> _pendingAllocations = [];
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  final Map<String, TextEditingController> _kgControllers = {};
  final Map<String, TextEditingController> _pktControllers = {};
  bool _isSyncing = false;

  double _totalAllocatedKg = 0.0;
  int _totalPackets = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadScreenData();
    });
  }

  @override
  void dispose() {
    for (final c in _kgControllers.values) {
      c.dispose();
    }
    for (final c in _pktControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  double _getSizeInKg(String packSizeStr) {
    final lower = packSizeStr.toLowerCase().trim();

    // Compound bags like "50g-1kg" or "50g - 1 kg bag"
    if (lower.contains('50') && (lower.contains('1kg') || lower.contains('1 kg'))) {
      return 1.0;
    }

    final kgMatch = RegExp(r'([0-9.]+)\s*kg').firstMatch(lower);
    if (kgMatch != null) {
      return double.tryParse(kgMatch.group(1) ?? '') ?? 0.0;
    }

    final gMatch = RegExp(r'([0-9.]+)\s*(?:grams|gram|gm|g)').firstMatch(lower);
    if (gMatch != null) {
      final grams = double.tryParse(gMatch.group(1) ?? '') ?? 0.0;
      return grams / 1000.0;
    }

    return 0.0;
  }

  String _formatKg(double kg) {
    if (kg <= 0) return '';
    final str = kg.toStringAsFixed(3);
    return str.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  Future<void> _loadScreenData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final db = Provider.of<DatabaseService>(context, listen: false);
      await db.refreshProductsAndStock();

      final filtered = db.products
          .where((p) => p.masterProductId == widget.batch.masterProductId)
          .toList()
        ..sort((a, b) => _getSizeInKg(a.packSize).compareTo(_getSizeInKg(b.packSize)));

      List<dynamic> pending = [];
      if (widget.batch.id != null && widget.batch.id!.isNotEmpty) {
        final history = await db.fetchAllocationsByFgBatch(widget.batch.id!);
        pending = history.where((a) => a['status'] == 'PENDING_STOCK_APPROVAL').toList();
      }

      for (final p in filtered) {
        _kgControllers.putIfAbsent(p.id, () => TextEditingController());
        _pktControllers.putIfAbsent(p.id, () => TextEditingController());
      }

      if (!mounted) return;
      setState(() {
        _products = filtered;
        _pendingAllocations = pending;
        _isLoading = false;
      });
      _recalculateTotals();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to load packaging variants: $e';
        _isLoading = false;
      });
    }
  }

  void _onKgChanged(Product p, String value) {
    if (_isSyncing) return;
    _isSyncing = true;
    final kg = double.tryParse(value.trim()) ?? 0.0;
    final sizeInKg = _getSizeInKg(p.packSize);
    final pkts = (kg > 0 && sizeInKg > 0) ? (kg / sizeInKg + 1e-9).floor() : 0;
    _pktControllers[p.id]?.text = pkts > 0 ? '$pkts' : '';
    _isSyncing = false;
    _recalculateTotals();
  }

  void _onPacketsChanged(Product p, String value) {
    if (_isSyncing) return;
    _isSyncing = true;
    final pkts = int.tryParse(value.trim()) ?? 0;
    final sizeInKg = _getSizeInKg(p.packSize);
    final kg = (pkts > 0 && sizeInKg > 0) ? pkts * sizeInKg : 0.0;
    _kgControllers[p.id]?.text = kg > 0 ? _formatKg(kg) : '';
    _isSyncing = false;
    _recalculateTotals();
  }

  void _fillRemainingForProduct(Product p) {
    final sizeInKg = _getSizeInKg(p.packSize);
    if (sizeInKg <= 0) return;

    final currentPkts = int.tryParse(_pktControllers[p.id]?.text.trim() ?? '') ?? 0;
    final currentUsedByThis = currentPkts * sizeInKg;
    final remainingGlobal = widget.batch.currentQuantity - _totalAllocatedKg;
    final availableForThis = currentUsedByThis + remainingGlobal;

    if (availableForThis <= 0) return;
    final maxPkts = (availableForThis / sizeInKg + 1e-9).floor();
    if (maxPkts <= 0) return;

    _isSyncing = true;
    _pktControllers[p.id]?.text = '$maxPkts';
    _kgControllers[p.id]?.text = _formatKg(maxPkts * sizeInKg);
    _isSyncing = false;
    _recalculateTotals();
  }

  void _incrementPackets(Product p, int delta) {
    final sizeInKg = _getSizeInKg(p.packSize);
    if (sizeInKg <= 0) return;
    final currentPkts = int.tryParse(_pktControllers[p.id]?.text.trim() ?? '') ?? 0;
    final nextPkts = (currentPkts + delta).clamp(0, 999999);
    _isSyncing = true;
    _pktControllers[p.id]?.text = nextPkts > 0 ? '$nextPkts' : '';
    _kgControllers[p.id]?.text = nextPkts > 0 ? _formatKg(nextPkts * sizeInKg) : '';
    _isSyncing = false;
    _recalculateTotals();
  }

  void _clearAll() {
    _isSyncing = true;
    for (final c in _kgControllers.values) {
      c.clear();
    }
    for (final c in _pktControllers.values) {
      c.clear();
    }
    _isSyncing = false;
    _recalculateTotals();
  }

  void _recalculateTotals() {
    double totalKg = 0.0;
    int totalPkts = 0;

    for (final p in _products) {
      final sizeInKg = _getSizeInKg(p.packSize);
      final pkts = int.tryParse(_pktControllers[p.id]?.text.trim() ?? '') ?? 0;
      if (pkts > 0 && sizeInKg > 0) {
        totalPkts += pkts;
        totalKg += pkts * sizeInKg;
      }
    }

    setState(() {
      _totalAllocatedKg = double.parse(totalKg.toStringAsFixed(4));
      _totalPackets = totalPkts;
    });
  }

  List<Map<String, dynamic>> _buildActiveItems() {
    final List<Map<String, dynamic>> items = [];
    for (final p in _products) {
      final sizeInKg = _getSizeInKg(p.packSize);
      final pkts = int.tryParse(_pktControllers[p.id]?.text.trim() ?? '') ?? 0;
      if (pkts > 0 && sizeInKg > 0) {
        final actualKg = double.parse((pkts * sizeInKg).toStringAsFixed(4));
        items.add({
          'productId': p.id,
          'productName': p.name,
          'packSize': p.packSize,
          'allocatedKg': actualKg,
          'packetCount': pkts,
        });
      }
    }
    return items;
  }

  void _onReviewPressed() {
    if (_totalAllocatedKg > widget.batch.currentQuantity + 1e-6) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Cannot allocate more than available bulk (${widget.batch.currentQuantity.toStringAsFixed(2)} kg).',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final activeItems = _buildActiveItems();
    if (activeItems.isEmpty || _totalPackets <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter weight or packet count for at least one pack size.'),
        ),
      );
      return;
    }

    _showApprovalReviewSheet(activeItems);
  }

  void _showApprovalReviewSheet(List<Map<String, dynamic>> activeItems) {
    final double remaining = (widget.batch.currentQuantity - _totalAllocatedKg).clamp(0.0, double.infinity);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.only(
            top: 16,
            left: 20,
            right: 20,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.verified_outlined, color: Colors.green.shade700, size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Confirm Packet Allocation',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${widget.batch.masterProductName ?? 'Product'} • ${widget.batch.batchNumber}',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildModalStat('Available Bulk', '${widget.batch.currentQuantity.toStringAsFixed(2)} kg', Colors.black87),
                    Container(height: 30, width: 1, color: Colors.grey.shade300),
                    _buildModalStat('Allocating', '${_totalAllocatedKg.toStringAsFixed(2)} kg', AppColors.primaryRed),
                    Container(height: 30, width: 1, color: Colors.grey.shade300),
                    _buildModalStat('Remaining', '${remaining.toStringAsFixed(2)} kg', Colors.green.shade700),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'PACKAGE BREAKDOWN',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.5, color: Colors.grey),
                  ),
                  Text(
                    'Total: $_totalPackets Packets',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.green.shade800),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  itemCount: activeItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = activeItems[index];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item['packSize'],
                              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue.shade800, fontSize: 13),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${(item['allocatedKg'] as double).toStringAsFixed(2)} kg Powder',
                                  style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
                                ),
                                Text(
                                  'Yield: ${item['packetCount']} packets',
                                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.green.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.green.shade200),
                            ),
                            child: Text(
                              '${item['packetCount']} Pkts',
                              style: TextStyle(color: Colors.green.shade800, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50.withAlpha(128),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, size: 16, color: Colors.blue.shade700),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Confirming immediately credits sealed packets into retail stock and deducts bulk powder.',
                        style: TextStyle(fontSize: 11, color: Colors.blue.shade900),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  _submitAllocation(activeItems);
                },
                icon: const Icon(Icons.check_circle_outline, color: Colors.white),
                label: Text(
                  'APPROVE & CREDIT $_totalPackets PACKETS',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 2,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildModalStat(String label, String value, Color color) {
    return Column(
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
      ],
    );
  }

  Future<void> _submitAllocation(List<Map<String, dynamic>> items) async {
    if (widget.batch.id == null || widget.batch.id!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid batch ID'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    final db = Provider.of<DatabaseService>(context, listen: false);

    final result = await db.allocateFinishedGoodsPackaging(
      fgBatchId: widget.batch.id!,
      allocations: items
          .map((i) => {
                'productId': i['productId'],
                'allocatedKg': i['allocatedKg'],
                'packetCount': i['packetCount'],
              })
          .toList(),
      autoApprove: true,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (result['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Credited $_totalPackets packets into retail inventory!'),
              ),
            ],
          ),
          backgroundColor: Colors.green.shade800,
          duration: const Duration(seconds: 3),
        ),
      );
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['message'] ?? 'Packaging allocation failed.'),
          backgroundColor: Colors.red.shade800,
          duration: const Duration(seconds: 4),
        ),
      );
      // Reload pending allocations in case one was blocking
      _loadScreenData();
    }
  }

  Future<void> _handleApprovePending(String allocId) async {
    setState(() => _isSubmitting = true);
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.approvePendingAllocation(allocId);
    if (!mounted) return;
    setState(() => _isSubmitting = false);
    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pending allocation approved!'), backgroundColor: Colors.green),
      );
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['message'] ?? 'Failed to approve'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _handleCancelPending(String allocId) async {
    setState(() => _isSubmitting = true);
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.cancelPendingAllocation(allocId);
    if (!mounted) return;
    setState(() => _isSubmitting = false);
    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pending allocation cleared.'), backgroundColor: Colors.orange),
      );
      _loadScreenData();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['message'] ?? 'Failed to clear pending allocation'), backgroundColor: Colors.red),
      );
    }
  }

  void _showAddVariantDialog() {
    final db = Provider.of<DatabaseService>(context, listen: false);
    final packSizeController = TextEditingController(text: '100g');
    final priceController = TextEditingController();
    final mrpController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    ProductCategory? selectedCategory = db.categories.isNotEmpty ? db.categories.first : null;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text('Add Packet Variant for ${widget.batch.masterProductName ?? 'Product'}'),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: packSizeController,
                        decoration: const InputDecoration(
                          labelText: 'Pack Size (e.g., 50g, 100g, 500g, 1kg)',
                          border: OutlineInputBorder(),
                        ),
                        validator: (val) => val == null || val.trim().isEmpty
                            ? 'Enter pack size'
                            : (_getSizeInKg(val.trim()) <= 0 ? 'Use g or kg (e.g., 100g, 1kg)' : null),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: priceController,
                        decoration: const InputDecoration(
                          labelText: 'Wholesale Price (₹)',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        validator: (val) => val == null || double.tryParse(val.trim()) == null ? 'Enter valid price' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: mrpController,
                        decoration: const InputDecoration(
                          labelText: 'MRP Price (₹) [Optional]',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      ),
                      if (db.categories.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<ProductCategory>(
                          value: selectedCategory,
                          decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
                          items: db.categories.map((c) => DropdownMenuItem(value: c, child: Text(c.name))).toList(),
                          onChanged: (val) => setDialogState(() => selectedCategory = val),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                ElevatedButton(
                  onPressed: () async {
                    if (!formKey.currentState!.validate()) return;
                    final packSize = packSizeController.text.trim();
                    final baseName = widget.batch.masterProductName ?? 'Product';
                    final newProd = Product(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      name: '$baseName $packSize',
                      packSize: packSize,
                      wholesalePrice: double.parse(priceController.text.trim()),
                      originalPrice: double.tryParse(mrpController.text.trim()) ?? 0.0,
                      remainingStock: 0.0,
                      masterProductId: widget.batch.masterProductId,
                      categoryId: selectedCategory?.id ?? '',
                    );
                    await db.addProduct(newProd);
                    if (ctx.mounted) Navigator.pop(ctx);
                    _loadScreenData();
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryGreen, foregroundColor: Colors.white),
                  child: const Text('Add Variant'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildPendingBanner() {
    if (_pendingAllocations.isEmpty) return const SizedBox.shrink();
    return Column(
      children: _pendingAllocations.map((alloc) {
        final allocId = (alloc['_id'] ?? alloc['id'] ?? '').toString();
        final allocNo = alloc['allocationNumber'] ?? 'Pending';
        final totalKg = alloc['totalAllocatedKg'] ?? 0;
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.amber.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.amber.shade400),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.pending_actions, color: Colors.amber.shade900, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pending Allocation: $allocNo ($totalKg kg)',
                      style: TextStyle(fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isSubmitting ? null : () => _handleCancelPending(allocId),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red.shade700,
                        side: BorderSide(color: Colors.red.shade300),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Clear Pending'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isSubmitting ? null : () => _handleApprovePending(allocId),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade700,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Approve Now'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildVariantCard(Product p) {
    final sizeInKg = _getSizeInKg(p.packSize);
    final kgCtrl = _kgControllers[p.id]!;
    final pktCtrl = _pktControllers[p.id]!;
    final pkts = int.tryParse(pktCtrl.text.trim()) ?? 0;
    final remainingGlobal = widget.batch.currentQuantity - _totalAllocatedKg;
    final canFill = sizeInKg > 0 && remainingGlobal >= sizeInKg - 1e-6;
    final displayPackSize = p.packSize.toLowerCase().replaceAll(' ', '') == '50g-1kg'
        ? '50g (1kg Bag)'
        : p.packSize;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: pkts > 0 ? Colors.green.shade300 : Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    displayPackSize,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.indigo.shade900),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Current Stock: ${p.remainingStock.toInt()} pkts',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (canFill)
                  TextButton(
                    onPressed: () => _fillRemainingForProduct(p),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: Colors.indigo.shade50,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                    ),
                    child: Text(
                      'Fill Left',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.indigo.shade800),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: kgCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Weight (kg)',
                      hintText: '0.0',
                      suffixText: 'kg',
                      border: OutlineInputBorder(),
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    ),
                    onChanged: (val) => _onKgChanged(p, val),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: pktCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Packets',
                      hintText: '0',
                      suffixText: 'pkts',
                      border: OutlineInputBorder(),
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    ),
                    onChanged: (val) => _onPacketsChanged(p, val),
                  ),
                ),
              ],
            ),
            if (sizeInKg > 0) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  _buildQuickChip('+10 pkts', () => _incrementPackets(p, 10)),
                  const SizedBox(width: 6),
                  _buildQuickChip('+50 pkts', () => _incrementPackets(p, 50)),
                  if (pkts > 0) ...[
                    const SizedBox(width: 6),
                    _buildQuickChip('Clear', () => _incrementPackets(p, -pkts), isDestructive: true),
                  ],
                  const Spacer(),
                  if (pkts > 0)
                    Text(
                      '= ${(pkts * sizeInKg).toStringAsFixed(2)} kg',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.green.shade800),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQuickChip(String label, VoidCallback onTap, {bool isDestructive = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isDestructive ? Colors.red.shade50 : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: isDestructive ? Colors.red.shade200 : Colors.grey.shade300),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isDestructive ? Colors.red.shade700 : Colors.grey.shade800,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double remaining = double.parse((widget.batch.currentQuantity - _totalAllocatedKg).toStringAsFixed(4));
    final bool isError = remaining < -1e-6;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Packaging Allocation'),
        backgroundColor: Colors.indigo.shade800,
        actions: [
          if (_totalPackets > 0)
            TextButton(
              onPressed: _clearAll,
              child: const Text('Clear', style: TextStyle(color: Colors.white)),
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadScreenData,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: ResponsiveContainer(
        maxWidth: 960,
        child: Stack(
          children: [
          _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _errorMessage != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(_errorMessage!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            ElevatedButton(onPressed: _loadScreenData, child: const Text('Retry')),
                          ],
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Batch Info Card
                                Card(
                                  elevation: 2,
                                  color: Colors.indigo.shade50,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14.0),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                widget.batch.masterProductName ?? 'Finished Good',
                                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                              ),
                                            ),
                                            Chip(
                                              label: Text(
                                                widget.batch.batchNumber,
                                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                                              ),
                                              backgroundColor: Colors.indigo.shade700,
                                              visualDensity: VisualDensity.compact,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              'Batch Yield: ${widget.batch.initialQuantity.toStringAsFixed(2)} kg',
                                              style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                                            ),
                                            Text(
                                              'Available: ${widget.batch.currentQuantity.toStringAsFixed(2)} kg',
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.indigo.shade900,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                _buildPendingBanner(),

                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      'Pack Sizes (Enter Weight or Packets)',
                                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                    ),
                                    TextButton.icon(
                                      onPressed: _showAddVariantDialog,
                                      icon: const Icon(Icons.add, size: 16),
                                      label: const Text('Add Size', style: TextStyle(fontSize: 12)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),

                                if (_products.isEmpty)
                                  Card(
                                    child: Padding(
                                      padding: const EdgeInsets.all(20),
                                      child: Column(
                                        children: [
                                          Icon(Icons.inventory_2_outlined, size: 42, color: Colors.grey.shade400),
                                          const SizedBox(height: 10),
                                          const Text(
                                            'No packet sizes configured for this product yet.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(fontWeight: FontWeight.w600),
                                          ),
                                          const SizedBox(height: 12),
                                          ElevatedButton.icon(
                                            onPressed: _showAddVariantDialog,
                                            icon: const Icon(Icons.add),
                                            label: const Text('Add First Packet Variant'),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: Colors.indigo.shade700,
                                              foregroundColor: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else
                                  ..._products.map(_buildVariantCard),
                              ],
                            ),
                          ),
                        ),

                        // Bottom Live Summary + Action Button
                        Container(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 8,
                                offset: const Offset(0, -2),
                              ),
                            ],
                          ),
                          child: SafeArea(
                            top: false,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    _buildModalStat('Allocating', '${_totalAllocatedKg.toStringAsFixed(2)} kg', Colors.indigo.shade800),
                                    _buildModalStat('Total Packets', '$_totalPackets pkts', Colors.green.shade800),
                                    _buildModalStat(
                                      'Remaining Bulk',
                                      '${remaining.toStringAsFixed(2)} kg',
                                      isError ? Colors.red : Colors.black87,
                                    ),
                                  ],
                                ),
                                if (isError)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 6.0),
                                    child: Text(
                                      'Insufficient bulk quantity. Please reduce allocated amounts.',
                                      style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 12),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                const SizedBox(height: 10),
                                ElevatedButton.icon(
                                  onPressed: (_isSubmitting || isError || _totalPackets <= 0) ? null : _onReviewPressed,
                                  icon: const Icon(Icons.assignment_turned_in_outlined, color: Colors.white),
                                  label: Text(
                                    _totalPackets > 0
                                        ? 'REVIEW & ALLOCATE $_totalPackets PACKETS'
                                        : 'ENTER PACKETS TO ALLOCATE',
                                    style: const TextStyle(fontSize: 15, color: Colors.white, fontWeight: FontWeight.bold),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primaryRed,
                                    padding: const EdgeInsets.symmetric(vertical: 14),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
          if (_isSubmitting)
            Container(
              color: Colors.black38,
              child: const Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
      ),
    );
  }
}
