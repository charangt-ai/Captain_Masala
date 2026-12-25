import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/database_service.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/models/production_plan.dart';
import '../../core/models/master_product.dart';
import '../../core/models/manufacturing_batch.dart';
import 'finished_goods_screen.dart';

class QualityControlScreen extends StatefulWidget {
  final String? initialPlanId;
  final String? initialBatchId;
  final ManufacturingBatch? batch;

  const QualityControlScreen({
    super.key,
    this.initialPlanId,
    this.initialBatchId,
    this.batch,
  });

  @override
  State<QualityControlScreen> createState() => _QualityControlScreenState();
}

class _QualityControlScreenState extends State<QualityControlScreen> {
  List<ProductionPlan> _pendingQCPlans = [];
  List<ManufacturingBatch> _pendingQCBatches = [];
  String? _selectedPlanId;
  String? _selectedBatchId;
  ProductionPlan? _selectedPlan;
  ManufacturingBatch? _selectedBatch;
  bool _isLoading = true;
  bool _isSubmitting = false;

  final TextEditingController _batchWeightController = TextEditingController();
  final TextEditingController _sampleSizeController = TextEditingController();
  final TextEditingController _remarksController = TextEditingController();
  final TextEditingController _rejectionController = TextEditingController();
  
  String _overallResult = 'PASSED';
  
  // Dynamic parameters based on master product
  List<Map<String, dynamic>> _qcParameters = [];
  final Map<String, TextEditingController> _actualValueControllers = {};

  @override
  void initState() {
    super.initState();
    if (widget.batch != null) {
      _selectedBatch = widget.batch;
      _selectedBatchId = widget.batch!.id;
      _initBatchState(widget.batch!);
      setState(() => _isLoading = false);
    } else {
      _loadPendingQCPlans();
    }
  }

  void _initBatchState(ManufacturingBatch batch) {
    _batchWeightController.text = batch.finalOutputWeight > 0 
        ? batch.finalOutputWeight.toStringAsFixed(1)
        : (batch.totalRawMaterialQuantity > 0 ? batch.totalRawMaterialQuantity.toStringAsFixed(1) : '100.0');

    if (_sampleSizeController.text.isEmpty) {
      _sampleSizeController.text = '500';
    }

    for (var c in _actualValueControllers.values) {
      c.dispose();
    }
    _actualValueControllers.clear();

    _qcParameters = [
      {'name': 'Moisture Content', 'expected': '< 10%', 'unit': '%', 'actual': '7.5%', 'isPassed': true},
      {'name': 'Color & Visual Appearance', 'expected': 'Standard Uniform', 'unit': null, 'actual': 'Standard Red/Brown', 'isPassed': true},
      {'name': 'Aroma & Pungency', 'expected': 'Strong Authentic', 'unit': null, 'actual': 'Pass - Characteristic', 'isPassed': true},
      {'name': 'Granule Mesh Size', 'expected': 'Standard Ground Powder', 'unit': null, 'actual': 'Fine uniform mesh', 'isPassed': true},
      {'name': 'Foreign Matter / Admixture', 'expected': 'Nil / Absent', 'unit': null, 'actual': 'Nil', 'isPassed': true},
    ];

    for (var param in _qcParameters) {
      _actualValueControllers[param['name']] = TextEditingController(text: param['actual'] ?? '');
    }
  }

  Future<void> _loadPendingQCPlans() async {
    setState(() => _isLoading = true);
    final db = Provider.of<DatabaseService>(context, listen: false);

    // Fetch manufacturing batches awaiting QC
    final allBatches = await db.fetchMonthlyBatches();
    final pendingBatches = allBatches.where((b) {
      return b.status == 'QC_PENDING' || 
             b.status == 'PRODUCTION_COMPLETE' || 
             b.status == 'PENDING APPROVAL' ||
             (b.qcStatus == 'PENDING' && b.status != 'QC_PASSED' && b.status != 'QC_FAILED');
    }).toList();

    setState(() {
      _pendingQCBatches = pendingBatches;
      _isLoading = false;
    });

    final targetBatchId = widget.initialBatchId ?? widget.batch?.id;
    if (targetBatchId != null) {
      final matching = allBatches.where((b) => b.id == targetBatchId).firstOrNull;
      if (matching != null) {
        _onBatchSelected(matching.id);
        return;
      }
    }
    
    if (pendingBatches.isNotEmpty) {
      _onBatchSelected(pendingBatches.first.id);
    }
  }

  void _onBatchSelected(String? batchId) {
    if (batchId == null) return;
    final batch = _pendingQCBatches.firstWhere(
      (b) => b.id == batchId,
      orElse: () => _pendingQCBatches.first,
    );

    setState(() {
      _selectedBatchId = batch.id;
      _selectedBatch = batch;
      _selectedPlanId = null;
      _selectedPlan = null;

      _initBatchState(batch);
    });
  }

  void _onPlanIdSelected(String? planId) {
    if (planId == null) {
      setState(() {
        _selectedPlanId = null;
        _selectedPlan = null;
        _qcParameters.clear();
        for (var c in _actualValueControllers.values) {
          c.dispose();
        }
        _actualValueControllers.clear();
      });
      return;
    }

    final plan = _pendingQCPlans.firstWhere(
      (p) => p.id == planId,
      orElse: () => _pendingQCPlans.first,
    );

    setState(() {
      _selectedPlanId = plan.id;
      _selectedPlan = plan;
      _selectedBatchId = null;
      _selectedBatch = null;
      
      // Auto-prefill final batch weight with planned size if empty
      _batchWeightController.text = plan.plannedBatchSize > 0 
          ? plan.plannedBatchSize.toStringAsFixed(1) 
          : '100.0';
      if (_sampleSizeController.text.isEmpty) {
        _sampleSizeController.text = '500'; // Standard 500g QC sample
      }

      for (var c in _actualValueControllers.values) {
        c.dispose();
      }
      _actualValueControllers.clear();
    });

    setState(() {
      // Standard comprehensive QC parameters for spice processing
      _qcParameters = [
        {'name': 'Moisture Content', 'expected': '< 10%', 'unit': '%', 'actual': '7.5%', 'isPassed': true},
        {'name': 'Color & Visual Appearance', 'expected': 'Standard Uniform', 'unit': null, 'actual': 'Standard Red/Brown', 'isPassed': true},
        {'name': 'Aroma & Pungency', 'expected': 'Strong Authentic', 'unit': null, 'actual': 'Pass - Characteristic', 'isPassed': true},
        {'name': 'Granule Mesh Size', 'expected': 'Standard Ground Powder', 'unit': null, 'actual': 'Fine uniform mesh', 'isPassed': true},
        {'name': 'Foreign Matter / Admixture', 'expected': 'Nil / Absent', 'unit': null, 'actual': 'Nil', 'isPassed': true},
      ];

      for (var param in _qcParameters) {
        _actualValueControllers[param['name']] = TextEditingController(text: param['actual'] ?? '');
      }
    });
  }

  Future<void> _submitQC() async {
    if (_selectedPlan == null && _selectedBatch == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a batch or production plan first')),
      );
      return;
    }

    final weight = double.tryParse(_batchWeightController.text.trim()) ?? 0.0;
    if (weight <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid Final Batch Weight (> 0 kg)')),
      );
      return;
    }

    if (_overallResult == 'FAILED' && _rejectionController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a reason for rejection')),
      );
      return;
    }
    
    setState(() => _isSubmitting = true);
    final db = Provider.of<DatabaseService>(context, listen: false);
    
    final parameters = _qcParameters.map((param) {
      return {
        'name': param['name'],
        'expectedValue': param['expected'],
        'actualValue': _actualValueControllers[param['name']]?.text.trim() ?? '',
        'unit': param['unit'],
        'isPassed': param['isPassed'] ?? false,
      };
    }).toList();

    final qcData = {
      if (_selectedPlan?.id != null) 'productionPlanId': _selectedPlan!.id,
      'manufacturingBatchId': _selectedBatch?.id ?? _selectedPlan?.manufacturingBatchId ?? _selectedPlan?.id,
      'parameters': parameters,
      'overallResult': _overallResult,
      'batchWeight': weight,
      'sampleSize': double.tryParse(_sampleSizeController.text.trim()) ?? 0.0,
      'remarks': _remarksController.text.trim(),
      'rejectionReason': _overallResult == 'FAILED' ? _rejectionController.text.trim() : '',
    };

    final result = await db.submitQualityControl(qcData);
    setState(() => _isSubmitting = false);

    if (result['success'] == true) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_overallResult == 'PASSED' 
            ? 'QC Passed! Finished Goods batch created and stock updated.' 
            : 'QC Report Submitted (${_overallResult}).'),
          backgroundColor: _overallResult == 'PASSED' ? Colors.green[800] : Colors.orange[800],
        ),
      );
      
      if (_overallResult == 'PASSED' || _overallResult == 'CONDITIONAL_PASS') {
        // Navigate to Finished Goods bulk inventory & packaging allocation
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const FinishedGoodsScreen()),
        );
      } else {
        _selectedPlanId = null;
        _selectedPlan = null;
        _selectedBatchId = null;
        _selectedBatch = null;
        _loadPendingQCPlans();
      }
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['message'] ?? 'Failed to submit QC report.'),
          backgroundColor: Colors.red[800],
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quality Control (QC)'),
        backgroundColor: Colors.amber[800],
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadPendingQCPlans,
            tooltip: 'Refresh Plans',
          )
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ResponsiveContainer(
              maxWidth: 960,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_selectedBatch == null && _pendingQCBatches.isEmpty) ...[
                    Expanded(
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.check_circle_outline, size: 64, color: Colors.green[300]),
                            const SizedBox(height: 16),
                            const Text(
                              'No batches currently awaiting QC inspection.',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Navigate to Stock Approval -> Batch Details to open QC for any batch.',
                              style: TextStyle(color: Colors.grey),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    if (widget.batch == null && _pendingQCBatches.length > 1)
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Batches Awaiting Quality Control',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.precision_manufacturing),
                        ),
                        value: _selectedBatchId,
                        items: _pendingQCBatches.map((b) {
                          return DropdownMenuItem<String>(
                            value: b.id,
                            child: Text(
                              '${b.batchNumber ?? "Batch"} - ${b.targetProductName} (${b.finalOutputWeight.toStringAsFixed(1)} kg)',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          );
                        }).toList(),
                        onChanged: _onBatchSelected,
                      ),
                    if (widget.batch == null && _pendingQCBatches.length > 1)
                      const SizedBox(height: 16),

                    if (_selectedBatch != null)
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Card(
                                color: Colors.amber.shade50,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                child: Padding(
                                  padding: const EdgeInsets.all(12.0),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: Colors.amber.shade200,
                                        child: Icon(Icons.verified, color: Colors.amber.shade900),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              _selectedBatch!.targetProductName ?? 'Unknown Product',
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Batch No: ${_selectedBatch!.batchNumber ?? "Direct Batch"} • Status: ${_selectedBatch!.status ?? "Awaiting QC"}',
                                              style: TextStyle(color: Colors.grey.shade800, fontSize: 13),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),

                              LayoutBuilder(
                                builder: (context, constraints) {
                                  if (constraints.maxWidth < 340) {
                                    return Column(
                                      children: [
                                        TextFormField(
                                          controller: _batchWeightController,
                                          decoration: const InputDecoration(
                                            labelText: 'Final Batch Weight (kg)',
                                            border: OutlineInputBorder(),
                                            suffixText: 'kg',
                                          ),
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        ),
                                        const SizedBox(height: 12),
                                        TextFormField(
                                          controller: _sampleSizeController,
                                          decoration: const InputDecoration(
                                            labelText: 'Sample Size (g)',
                                            border: OutlineInputBorder(),
                                            suffixText: 'g',
                                          ),
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        ),
                                      ],
                                    );
                                  }
                                  return Row(
                                    children: [
                                      Expanded(
                                        child: TextFormField(
                                          controller: _batchWeightController,
                                          decoration: const InputDecoration(
                                            labelText: 'Final Batch Weight (kg)',
                                            border: OutlineInputBorder(),
                                            suffixText: 'kg',
                                          ),
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: TextFormField(
                                          controller: _sampleSizeController,
                                          decoration: const InputDecoration(
                                            labelText: 'Sample Size (g)',
                                            border: OutlineInputBorder(),
                                            suffixText: 'g',
                                          ),
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 24),

                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'QC Laboratory Parameters',
                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${_qcParameters.where((p) => p['isPassed'] == true).length}/${_qcParameters.length} Passed',
                                    style: TextStyle(
                                      color: _qcParameters.every((p) => p['isPassed'] == true) ? Colors.green[800] : Colors.orange[800],
                                      fontWeight: FontWeight.bold,
                                    ),
                                  )
                                ],
                              ),
                              const SizedBox(height: 8),

                              ..._qcParameters.map((param) {
                                final isPassed = param['isPassed'] == true;
                                return Card(
                                  elevation: 1,
                                  margin: const EdgeInsets.symmetric(vertical: 4),
                                  shape: RoundedRectangleBorder(
                                    side: BorderSide(color: isPassed ? Colors.green.shade200 : Colors.red.shade200),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 8.0),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          flex: 5,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                param['name'],
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'Std: ${param['expected']}',
                                                style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          flex: 4,
                                          child: TextFormField(
                                            controller: _actualValueControllers[param['name']],
                                            decoration: const InputDecoration(
                                              labelText: 'Actual Result',
                                              isDense: true,
                                              contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                              border: OutlineInputBorder(),
                                            ),
                                            style: const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        InkWell(
                                          borderRadius: BorderRadius.circular(4),
                                          onTap: () {
                                            setState(() {
                                              param['isPassed'] = !(param['isPassed'] == true);
                                            });
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Checkbox(
                                                  value: param['isPassed'],
                                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                  visualDensity: VisualDensity.compact,
                                                  activeColor: Colors.green[800],
                                                  onChanged: (val) {
                                                    setState(() {
                                                      param['isPassed'] = val ?? false;
                                                    });
                                                  },
                                                ),
                                                Text(
                                                  isPassed ? 'Pass' : 'Fail',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                    color: isPassed ? Colors.green[800] : Colors.red[800],
                                                  ),
                                                )
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),

                              const SizedBox(height: 24),
                              DropdownButtonFormField<String>(
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Overall Result Decision',
                                  border: OutlineInputBorder(),
                                ),
                                value: _overallResult,
                                items: const [
                                  DropdownMenuItem(value: 'PASSED', child: Text('PASSED (Approve for Packaging)', overflow: TextOverflow.ellipsis)),
                                  DropdownMenuItem(value: 'CONDITIONAL_PASS', child: Text('CONDITIONAL PASS', overflow: TextOverflow.ellipsis)),
                                  DropdownMenuItem(value: 'FAILED', child: Text('FAILED (Reject Batch)', overflow: TextOverflow.ellipsis)),
                                  DropdownMenuItem(value: 'PENDING', child: Text('PENDING INSPECTION', overflow: TextOverflow.ellipsis)),
                                ],
                                onChanged: (val) {
                                  setState(() {
                                    _overallResult = val!;
                                  });
                                },
                              ),
                              const SizedBox(height: 16),

                              if (_overallResult == 'FAILED') ...[
                                TextFormField(
                                  controller: _rejectionController,
                                  decoration: const InputDecoration(
                                    labelText: 'Reason for Rejection *',
                                    border: OutlineInputBorder(),
                                    hintText: 'Describe failure or non-compliance observed',
                                  ),
                                  maxLines: 2,
                                ),
                                const SizedBox(height: 16),
                              ],

                              TextFormField(
                                controller: _remarksController,
                                decoration: const InputDecoration(
                                  labelText: 'Inspector Remarks & Notes',
                                  border: OutlineInputBorder(),
                                  hintText: 'Additional observations, moisture meter readings, etc.',
                                ),
                                maxLines: 2,
                              ),
                              const SizedBox(height: 24),

                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: ElevatedButton.icon(
                                  onPressed: _isSubmitting ? null : _submitQC,
                                  icon: _isSubmitting 
                                      ? const SizedBox.shrink() 
                                      : const Icon(Icons.verified, color: Colors.white),
                                  label: _isSubmitting
                                      ? const CircularProgressIndicator(color: Colors.white)
                                      : Text(
                                          _overallResult == 'PASSED'
                                              ? 'Approve & Create Finished Goods'
                                              : 'Submit QC Decision',
                                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                        ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _overallResult == 'PASSED' ? Colors.green[800] : Colors.amber[900],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 24),
                            ],
                          ),
                        ),
                      ),
                  ]
                ],
              ),
            ),
            ),
    );
  }
}
