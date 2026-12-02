import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../core/services/api_config.dart';
import '../../core/theme.dart';

enum RawMaterialSection {
  pureSpice,
  rawMasala,
}

class RawMaterialEntryScreen extends StatefulWidget {
  final Map<String, dynamic>? initialData;
  final RawMaterialSection section;

  const RawMaterialEntryScreen({
    Key? key,
    this.initialData,
    this.section = RawMaterialSection.pureSpice,
  }) : super(key: key);

  @override
  _RawMaterialEntryScreenState createState() => _RawMaterialEntryScreenState();
}

class _RawMaterialEntryScreenState extends State<RawMaterialEntryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _stockController = TextEditingController();
  final _priceController = TextEditingController();
  final _gstController = TextEditingController();
  final _supplierController = TextEditingController();
  
  late RawMaterialSection _currentSection;
  String _selectedUnit = 'kg';
  bool _isLoading = false;

  final List<String> _units = ['kg', 'g', 'liters', 'pieces', 'bags'];

  @override
  void initState() {
    super.initState();
    _currentSection = widget.section;

    if (widget.initialData != null) {
      final item = widget.initialData!;
      _nameController.text = item['name'] ?? '';
      _stockController.text = (item['currentStock']?.toString() ?? '0');
      _priceController.text = (item['costPerUnit']?.toString() ?? item['unitPrice']?.toString() ?? '');
      _gstController.text = (item['gst']?.toString() ?? '0');
      
      // Clean supplier name from internal metadata tags
      final rawSupplier = item['supplierName'] ?? '';
      _supplierController.text = rawSupplier.replaceAll('[RAW_MASALA]', '').trim();
      
      _selectedUnit = item['unit'] ?? 'kg';

      // Deduce section from existing category, supplier tag, or name
      final cat = (item['category'] ?? '').toString().toUpperCase();
      final name = (item['name'] ?? '').toString().toLowerCase();
      final hasRawMasalaTag = rawSupplier.contains('[RAW_MASALA]');

      if (hasRawMasalaTag ||
          cat == 'RAW_MASALA' ||
          cat == 'BLENDED_SPICE' ||
          name.contains('powder') ||
          name.contains('masala') ||
          name.contains('blend') ||
          name.contains('ground') ||
          name.contains('mix') ||
          name.contains('premix')) {
        _currentSection = RawMaterialSection.rawMasala;
      } else {
        _currentSection = RawMaterialSection.pureSpice;
      }
    }

    _stockController.addListener(_onFieldChanged);
    _priceController.addListener(_onFieldChanged);
    _gstController.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    setState(() {});
  }

  double get _quantity => double.tryParse(_stockController.text.trim()) ?? 0.0;
  double get _unitPrice => double.tryParse(_priceController.text.trim()) ?? 0.0;
  double get _gstRate => double.tryParse(_gstController.text.trim()) ?? 0.0;

  double get _subtotal => _quantity * _unitPrice;
  double get _taxAmount => _subtotal * (_gstRate / 100);
  double get _totalEstimatedCost => _subtotal + _taxAmount;

  bool get _isEdit => widget.initialData != null;
  bool get _isPureSpice => _currentSection == RawMaterialSection.pureSpice;

  Future<void> _submitStock() async {
    if (!_formKey.currentState!.validate()) return;
    
    setState(() {
      _isLoading = true;
    });

    try {
      final storage = const FlutterSecureStorage();
      final token = await storage.read(key: 'jwt_token');

      final materialId = widget.initialData?['_id'] ?? widget.initialData?['id'];
      final url = _isEdit 
          ? '${ApiConfig.baseUrl}/inventory/raw-materials/$materialId'
          : '${ApiConfig.baseUrl}/inventory/raw-materials';

      final userSupplier = _supplierController.text.trim();
      // Embed [RAW_MASALA] tag into supplierName so categorization persists reliably
      final finalSupplier = _isPureSpice
          ? userSupplier.replaceAll('[RAW_MASALA]', '').trim()
          : (userSupplier.isEmpty ? '[RAW_MASALA]' : '[RAW_MASALA] $userSupplier');

      final requestBody = {
        'name': _nameController.text.trim(),
        'currentStock': _quantity,
        'unit': _selectedUnit,
        'costPerUnit': _unitPrice,
        'totalCost': _subtotal,
        'gst': _gstRate,
        'category': _isPureSpice ? 'CORE_SPICE' : 'RAW_MASALA',
        'supplierName': finalSupplier,
      };

      final response = _isEdit
          ? await http.put(
              Uri.parse(url),
              headers: {
                'Content-Type': 'application/json',
                if (token != null) 'Authorization': 'Bearer $token',
              },
              body: json.encode(requestBody),
            )
          : await http.post(
              Uri.parse(url),
              headers: {
                'Content-Type': 'application/json',
                if (token != null) 'Authorization': 'Bearer $token',
              },
              body: json.encode(requestBody),
            );

      if (response.statusCode == 201 || response.statusCode == 200) {
        if (!mounted) return;
        final itemName = _nameController.text.trim();
        final successMsg = _isEdit
            ? 'Updated "$itemName" successfully!'
            : 'Added "$itemName" to ${_isPureSpice ? "Pure Spices" : "Raw Masalas"}!';

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMsg),
            backgroundColor: Colors.green.shade800,
          ),
        );
        Navigator.pop(context, true);
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed: ${response.body}'),
            backgroundColor: Colors.red.shade800,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red.shade800,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _stockController.removeListener(_onFieldChanged);
    _priceController.removeListener(_onFieldChanged);
    _gstController.removeListener(_onFieldChanged);
    _nameController.dispose();
    _stockController.dispose();
    _priceController.dispose();
    _gstController.dispose();
    _supplierController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeColor = _isPureSpice ? Colors.green.shade700 : Colors.deepOrange.shade700;
    final pageTitle = _isEdit
        ? (_isPureSpice ? 'Edit Pure Raw Material' : 'Edit Raw Masala')
        : (_isPureSpice ? 'Add Pure Raw Material' : 'Add Raw Masala Stock');

    return Scaffold(
      appBar: AppBar(
        title: Text(pageTitle),
        backgroundColor: themeColor,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Section Indicator Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _isPureSpice ? Colors.green.shade50 : Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _isPureSpice ? Colors.green.shade200 : Colors.orange.shade200,
                  ),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: themeColor,
                      child: Icon(
                        _isPureSpice ? Icons.eco : Icons.blender,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isPureSpice
                                ? 'Pure Raw Material Section'
                                : 'Raw Masala / Ground Blend Section',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: themeColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _isPureSpice
                                ? 'Whole, unprocessed spices (e.g. Black Pepper, Cardamom, Cloves, Bay Leaves)'
                                : 'Ground spices & blends (e.g. Pepper Powder, Chilli Powder) used as ingredients in manufacturing',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Card containing input fields
              Card(
                elevation: 3,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Section Switcher (Only when adding new stock)
                      if (!_isEdit) ...[
                        Row(
                          children: [
                            const Text(
                              'Inventory Section:',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            const Spacer(),
                            ChoiceChip(
                              label: const Text('Pure Spices'),
                              avatar: const Icon(Icons.eco, size: 16),
                              selected: _isPureSpice,
                              selectedColor: Colors.green.shade100,
                              onSelected: (selected) {
                                if (selected) {
                                  setState(() {
                                    _currentSection = RawMaterialSection.pureSpice;
                                  });
                                }
                              },
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: const Text('Raw Masalas'),
                              avatar: const Icon(Icons.blender, size: 16),
                              selected: !_isPureSpice,
                              selectedColor: Colors.orange.shade100,
                              onSelected: (selected) {
                                if (selected) {
                                  setState(() {
                                    _currentSection = RawMaterialSection.rawMasala;
                                  });
                                }
                              },
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                      ],

                      // Name Field
                      TextFormField(
                        controller: _nameController,
                        decoration: InputDecoration(
                          labelText: _isPureSpice
                              ? 'Pure Raw Material Name'
                              : 'Raw Masala / Powder Name',
                          hintText: _isPureSpice
                              ? 'e.g. Black Pepper, Cardamom, Bay Leaves'
                              : 'e.g. Pepper Powder, Chilli Powder, Turmeric Powder',
                          border: const OutlineInputBorder(),
                          prefixIcon: Icon(_isPureSpice ? Icons.spa : Icons.blender_outlined),
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty ? 'Please enter a name' : null,
                      ),
                      const SizedBox(height: 16),

                      // Stock & Unit Row
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _stockController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
                              ],
                              decoration: InputDecoration(
                                labelText: _isEdit ? 'Current Stock' : 'Initial Stock',
                                border: const OutlineInputBorder(),
                                prefixIcon: const Icon(Icons.inventory_2_outlined),
                              ),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty ? 'Required' : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 1,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              value: _selectedUnit,
                              decoration: const InputDecoration(
                                labelText: 'Unit',
                                border: OutlineInputBorder(),
                              ),
                              items: _units.map((unit) {
                                return DropdownMenuItem(
                                  value: unit,
                                  child: Text(unit, overflow: TextOverflow.ellipsis),
                                );
                              }).toList(),
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() {
                                    _selectedUnit = value;
                                  });
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Purchase Price / Unit Cost
                      TextFormField(
                        controller: _priceController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
                        ],
                        decoration: InputDecoration(
                          labelText: 'Price per Unit (₹/$_selectedUnit)',
                          prefixText: '₹ ',
                          border: const OutlineInputBorder(),
                          prefixIcon: const Icon(Icons.currency_rupee),
                          helperText: 'Purchase/Cost rate per $_selectedUnit (Optional)',
                        ),
                      ),
                      const SizedBox(height: 16),

                      // GST
                      TextFormField(
                        controller: _gstController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'GST % (Optional)',
                          border: OutlineInputBorder(),
                          suffixText: '%',
                          prefixIcon: Icon(Icons.receipt_long_outlined),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Supplier
                      TextFormField(
                        controller: _supplierController,
                        decoration: const InputDecoration(
                          labelText: 'Supplier Name (Optional)',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.local_shipping_outlined),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Live calculation preview card
                      if (_unitPrice > 0 || _quantity > 0)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.blueGrey.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.blueGrey.shade200),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Valuation Summary',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Colors.blueGrey,
                                ),
                              ),
                              const Divider(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Stock Subtotal (${_quantity.toStringAsFixed(1)} $_selectedUnit × ₹${_unitPrice.toStringAsFixed(2)}):',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  Text(
                                    '₹${_subtotal.toStringAsFixed(2)}',
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                              if (_gstRate > 0) ...[
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('GST (${_gstRate.toStringAsFixed(1)}%):',
                                        style: const TextStyle(fontSize: 12)),
                                    Text('+ ₹${_taxAmount.toStringAsFixed(2)}',
                                        style: const TextStyle(color: Colors.black87)),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Total Valuation:',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  Text(
                                    '₹${_totalEstimatedCost.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: themeColor,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 24),

                      // Submit Button
                      ElevatedButton(
                        onPressed: _isLoading ? null : _submitStock,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          backgroundColor: themeColor,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                _isEdit
                                    ? 'Save Changes'
                                    : (_isPureSpice
                                        ? 'Save Pure Raw Material'
                                        : 'Save Raw Masala Stock'),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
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
