import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/database_service.dart';
import 'reports_part1_screens.dart';
import 'widgets/report_shared_widgets.dart';

// ============================================================================
// 6. CATEGORYWISE SALES REPORT
// ============================================================================
class CategoryWiseSalesReportScreen extends StatefulWidget {
  const CategoryWiseSalesReportScreen({super.key});

  @override
  State<CategoryWiseSalesReportScreen> createState() => _CategoryWiseSalesReportScreenState();
}

class _CategoryWiseSalesReportScreenState extends State<CategoryWiseSalesReportScreen> with ReportDateMixin {
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  List<dynamic> _rows = [];

  static const _palette = [
    Color(0xFFC8102E),
    Color(0xFF1E88E5),
    Color(0xFF43A047),
    Color(0xFFFB8C00),
    Color(0xFF8E24AA),
    Color(0xFF00897B),
  ];

  @override
  void initState() {
    super.initState();
    initDatePreset('This Month');
    WidgetsBinding.instance.addPostFrameCallback((_) => loadReport());
  }

  @override
  Future<void> loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.fetchSuperAdminReport('category-wise', startDate: startDate, endDate: endDate);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _rows = List<dynamic>.from(res['data'] ?? []);
      } else {
        _error = res['message']?.toString() ?? 'Failed to load Categorywise Sales';
      }
    });
  }

  void _export(bool isPdf) {
    final headers = const ['Category', 'SKUs', 'Bills', 'Packets', 'Weight (kg)', 'Revenue', 'Share %'];
    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'Categorywise Sales Report',
        subtitle: currentDateRangeLabel,
        summaryItems: [
          MapEntry('Categories', '${_summary['categoryCount'] ?? 0}'),
          MapEntry('Packets', '${_summary['totalPackets'] ?? 0}'),
          MapEntry('Revenue', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalRevenue']))),
        ],
        headers: headers,
        rows: _rows
            .map((r) => [
                  r['categoryName']?.toString() ?? '-',
                  '${r['skuCount'] ?? 0}',
                  '${r['billCount'] ?? 0}',
                  '${r['packetsSold'] ?? 0}',
                  ReportFormatters.asDouble(r['weightKg']).toStringAsFixed(1),
                  ReportFormatters.asDouble(r['netRevenue']).toStringAsFixed(0),
                  '${ReportFormatters.asDouble(r['sharePercent']).toStringAsFixed(1)}%',
                ])
            .toList(),
        filename: 'categorywise_sales.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'categorywise_sales.csv',
        subject: 'Categorywise Sales Report',
        headers: headers,
        rows: _rows
            .map((r) => [r['categoryName'], r['skuCount'], r['billCount'] ?? 0, r['packetsSold'], r['weightKg'], r['netRevenue'], r['sharePercent']])
            .toList(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Categorywise Sales'),
        backgroundColor: Colors.orange.shade800,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.picture_as_pdf), onPressed: () => _export(true)),
          IconButton(icon: const Icon(Icons.table_chart), onPressed: () => _export(false)),
          IconButton(icon: const Icon(Icons.refresh), onPressed: loadReport),
        ],
      ),
      body: Column(
        children: [
          ReportDateFilterBar(
            selectedPreset: selectedPreset,
            startDate: startDate,
            endDate: endDate,
            onPresetChanged: applyDatePreset,
            onPickCustomRange: pickCustomDateRange,
          ),
          const Divider(height: 1),
          Expanded(
            child: ReportStateView(
              isLoading: _isLoading,
              error: _error,
              isEmpty: _rows.isEmpty,
              emptyMessage: 'No category sales data found.',
              onRetry: loadReport,
              child: RefreshIndicator(
                onRefresh: loadReport,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    ReportHeroSummaryCard(
                      title: 'Total Category Sales',
                      primaryValue: ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['totalRevenue'])),
                      subtitle: '${_summary['categoryCount'] ?? 0} categories',
                      gradientColors: [Colors.deepOrange.shade800, Colors.orange.shade700],
                      metrics: [
                        MapEntry('Packets', '${_summary['totalPackets'] ?? 0}'),
                        MapEntry('Weight', '${ReportFormatters.asDouble(_summary['totalWeightKg']).toStringAsFixed(1)} kg'),
                        MapEntry('Period', selectedPreset),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_rows.isNotEmpty)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              const Text('Revenue Share by Category', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 180,
                                child: PieChart(
                                  PieChartData(
                                    sectionsSpace: 2,
                                    centerSpaceRadius: 36,
                                    sections: List.generate(_rows.length, (i) {
                                      final r = _rows[i];
                                      final pct = ReportFormatters.asDouble(r['sharePercent']);
                                      return PieChartSectionData(
                                        color: _palette[i % _palette.length],
                                        value: ReportFormatters.asDouble(r['netRevenue']),
                                        title: pct >= 7 ? '${pct.toStringAsFixed(0)}%' : '',
                                        radius: 52,
                                        titleStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                                      );
                                    }),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    ...List.generate(_rows.length, (i) {
                      final r = _rows[i];
                      final color = _palette[i % _palette.length];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.15), child: Icon(Icons.label, color: color, size: 18)),
                          title: Text(r['categoryName']?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 2),
                              Text('${r['skuCount']} SKUs • ${r['billCount'] ?? 0} bills • ${r['packetsSold']} pkts (${ReportFormatters.asDouble(r['weightKg']).toStringAsFixed(1)} kg)',
                                  style: const TextStyle(fontSize: 12)),
                            ],
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(ReportFormatters.inr.format(ReportFormatters.asDouble(r['netRevenue'])),
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: color)),
                              Text('${ReportFormatters.asDouble(r['sharePercent']).toStringAsFixed(1)}%',
                                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
                            ],
                          ),
                        ),
                      );
                    }),
                    ReportGrandTotalBar(
                      label: 'Total Across ${_summary['categoryCount'] ?? 0} Categories',
                      subtext: '${_summary['totalPackets'] ?? 0} packets • ${ReportFormatters.asDouble(_summary['totalWeightKg']).toStringAsFixed(1)} kg',
                      rightLabel: ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['totalRevenue'])),
                      accentColor: Colors.orange.shade900,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 7. EMPLOYEEWISE SALES REPORT
// ============================================================================
class EmployeeWiseSalesReportScreen extends StatefulWidget {
  const EmployeeWiseSalesReportScreen({super.key});

  @override
  State<EmployeeWiseSalesReportScreen> createState() => _EmployeeWiseSalesReportScreenState();
}

class _EmployeeWiseSalesReportScreenState extends State<EmployeeWiseSalesReportScreen> with ReportDateMixin {
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  List<dynamic> _rows = [];

  @override
  void initState() {
    super.initState();
    initDatePreset('This Month');
    WidgetsBinding.instance.addPostFrameCallback((_) => loadReport());
  }

  @override
  Future<void> loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.fetchSuperAdminReport('employee-wise', startDate: startDate, endDate: endDate);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _rows = List<dynamic>.from(res['data'] ?? []);
      } else {
        _error = res['message']?.toString() ?? 'Failed to load Employeewise Sales';
      }
    });
  }

  void _export(bool isPdf) {
    final headers = const ['Code', 'Employee', 'Mobile', 'Bills', 'Qty', 'Shops', 'Revenue', 'Collected', 'Coll %'];
    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'Employeewise Sales Report',
        subtitle: currentDateRangeLabel,
        summaryItems: [
          MapEntry('Personnel', '${_summary['employeeCount'] ?? 0}'),
          MapEntry('Total Bills', '${_summary['totalBills'] ?? 0}'),
          MapEntry('Revenue', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalRevenue']))),
          MapEntry('Collection Rate', '${ReportFormatters.asDouble(_summary['overallCollectionRate']).toStringAsFixed(1)}%'),
        ],
        headers: headers,
        rows: _rows
            .map((r) => [
                  r['employeeCode']?.toString() ?? '-',
                  r['sellerName']?.toString() ?? '-',
                  r['phoneNumber']?.toString() ?? '-',
                  '${r['billCount'] ?? 0}',
                  '${r['packetsSold'] ?? 0}',
                  '${r['shopsCovered'] ?? 0}',
                  ReportFormatters.asDouble(r['netRevenue']).toStringAsFixed(0),
                  ReportFormatters.asDouble(r['collected']).toStringAsFixed(0),
                  '${ReportFormatters.asDouble(r['collectionRate']).toStringAsFixed(1)}%',
                ])
            .toList(),
        filename: 'employeewise_sales.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'employeewise_sales.csv',
        subject: 'Employeewise Sales Report',
        headers: headers,
        rows: _rows
            .map((r) => [
                  r['employeeCode'],
                  r['sellerName'],
                  r['phoneNumber'],
                  r['billCount'],
                  r['packetsSold'],
                  r['shopsCovered'],
                  r['netRevenue'],
                  r['collected'],
                  r['collectionRate'],
                ])
            .toList(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Employeewise Sales'),
        backgroundColor: Colors.blue.shade800,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.picture_as_pdf), onPressed: () => _export(true)),
          IconButton(icon: const Icon(Icons.table_chart), onPressed: () => _export(false)),
          IconButton(icon: const Icon(Icons.refresh), onPressed: loadReport),
        ],
      ),
      body: Column(
        children: [
          ReportDateFilterBar(
            selectedPreset: selectedPreset,
            startDate: startDate,
            endDate: endDate,
            onPresetChanged: applyDatePreset,
            onPickCustomRange: pickCustomDateRange,
          ),
          const Divider(height: 1),
          Expanded(
            child: ReportStateView(
              isLoading: _isLoading,
              error: _error,
              isEmpty: _rows.isEmpty,
              emptyMessage: 'No employee sales activity found.',
              onRetry: loadReport,
              child: RefreshIndicator(
                onRefresh: loadReport,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    ReportHeroSummaryCard(
                      title: 'Team Sales Revenue',
                      primaryValue: ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['totalRevenue'])),
                      subtitle: '${_summary['employeeCount'] ?? 0} reps',
                      gradientColors: [Colors.blue.shade900, Colors.blue.shade700],
                      metrics: [
                        MapEntry('Total Bills', '${_summary['totalBills'] ?? 0}'),
                        MapEntry('Collected', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalCollected']))),
                        MapEntry('Coll. Rate', '${ReportFormatters.asDouble(_summary['overallCollectionRate']).toStringAsFixed(1)}%'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...List.generate(_rows.length, (i) {
                      final r = _rows[i];
                      final collRate = ReportFormatters.asDouble(r['collectionRate']);
                      final phone = (r['phoneNumber'] ?? '').toString();
                      final code = (r['employeeCode'] ?? '').toString();
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => BillWiseSalesReportScreen(
                                  initialPreset: selectedPreset,
                                  initialStartDate: startDate,
                                  initialEndDate: endDate,
                                  sellerIdFilter: r['sellerId']?.toString(),
                                  customTitle: '${r['sellerName']} Sales',
                                ),
                              ),
                            );
                          },
                          leading: ReportRankBadge(rank: i + 1),
                          title: Row(
                            children: [
                              Expanded(child: Text(r['sellerName']?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.bold))),
                              if (code.isNotEmpty) ...[
                                ReportBadge(text: code, color: Colors.blueGrey.shade700),
                                const SizedBox(width: 4),
                              ],
                              ReportBadge(text: (r['sellerRole'] ?? 'seller').toString().toUpperCase(), color: Colors.blue.shade700),
                            ],
                          ),
                          subtitle: Text(
                            '${phone.isNotEmpty ? '$phone • ' : ''}${r['billCount']} bills • ${r['packetsSold'] ?? 0} pkts • ${r['shopsCovered']} shops\nColl: ${collRate.toStringAsFixed(0)}% • Disc: ${ReportFormatters.inr.format(ReportFormatters.asDouble(r['discountGiven']))}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          trailing: Text(
                            ReportFormatters.inr.format(ReportFormatters.asDouble(r['netRevenue'])),
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.blue.shade900),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 8. SALES ORDER REPORT (Employee Summary Tab + Order Detail Tab)
// ============================================================================
class SalesOrderReportScreen extends StatefulWidget {
  const SalesOrderReportScreen({super.key});

  @override
  State<SalesOrderReportScreen> createState() => _SalesOrderReportScreenState();
}

class _SalesOrderReportScreenState extends State<SalesOrderReportScreen> with SingleTickerProviderStateMixin, ReportDateMixin {
  late TabController _tabCtrl;
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  List<dynamic> _employeeSummary = [];
  List<dynamic> _orders = [];
  String _statusFilter = 'All';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    initDatePreset('This Month');
    WidgetsBinding.instance.addPostFrameCallback((_) => loadReport());
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Future<void> loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.fetchSuperAdminReport('sales-orders', startDate: startDate, endDate: endDate);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _orders = List<dynamic>.from(res['data'] ?? []);
        final serverEmpSummary = List<dynamic>.from(res['employeeSummary'] ?? []);
        _employeeSummary = serverEmpSummary.isNotEmpty
            ? serverEmpSummary
            : _buildEmployeeSummaryFallback(_orders);
      } else {
        _error = res['message']?.toString() ?? 'Failed to load Sales Order Report';
      }
    });
  }

  List<Map<String, dynamic>> _buildEmployeeSummaryFallback(List<dynamic> orders) {
    final map = <String, Map<String, dynamic>>{};
    for (final raw in orders) {
      final o = raw as Map<String, dynamic>;
      final seller = (o['sellerName'] ?? 'Unknown').toString();
      final entry = map.putIfAbsent(seller, () => {
            'sellerName': seller,
            'totalOrders': 0,
            'deliveredCount': 0,
            'pendingCount': 0,
            'outForDeliveryCount': 0,
            'cancelledCount': 0,
            'totalAmount': 0.0,
            'gstAmount': 0.0,
          });
      entry['totalOrders'] = (entry['totalOrders'] as int) + 1;
      final isCancelled = o['status'] == 'Cancelled';
      if (isCancelled) {
        entry['cancelledCount'] = (entry['cancelledCount'] as int) + 1;
      } else {
        final amt = ReportFormatters.asDouble(o['finalAmount']);
        entry['totalAmount'] = (entry['totalAmount'] as double) + amt;
        entry['gstAmount'] = (entry['gstAmount'] as double) + (amt - (amt / 1.05));
        final deliv = (o['deliveryStatus'] ?? 'Delivered').toString();
        if (deliv == 'Delivered') {
          entry['deliveredCount'] = (entry['deliveredCount'] as int) + 1;
        } else if (deliv == 'Out for Delivery') {
          entry['outForDeliveryCount'] = (entry['outForDeliveryCount'] as int) + 1;
        } else {
          entry['pendingCount'] = (entry['pendingCount'] as int) + 1;
        }
      }
    }
    final list = map.values.map((e) {
      final active = (e['totalOrders'] as int) - (e['cancelledCount'] as int);
      final total = e['totalAmount'] as double;
      return {
        ...e,
        'avgOrderValue': active > 0 ? total / active : 0.0,
      };
    }).toList();
    list.sort((a, b) => (b['totalAmount'] as double).compareTo(a['totalAmount'] as double));
    return list;
  }

  List<dynamic> get _filteredOrders {
    if (_statusFilter == 'All') return _orders;
    if (_statusFilter == 'Cancelled') {
      return _orders.where((o) => o['status'] == 'Cancelled').toList();
    }
    if (_statusFilter == 'Pending Delivery') {
      return _orders.where((o) => o['status'] != 'Cancelled' && o['deliveryStatus'] != 'Delivered').toList();
    }
    return _orders.where((o) => o['status'] != 'Cancelled' && o['deliveryStatus'] == 'Delivered').toList();
  }

  void _export(bool isPdf) {
    final data = _filteredOrders;
    final headers = const ['Order #', 'Shop', 'Mobile', 'Seller', 'Packets', 'Amount', 'Delivery', 'Status', 'Age (d)'];
    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'Sales Order Fulfillment Report',
        subtitle: currentDateRangeLabel,
        summaryItems: [
          MapEntry('Employees', '${_summary['employeeCount'] ?? _employeeSummary.length}'),
          MapEntry('Total Orders', '${_summary['totalOrders'] ?? 0}'),
          MapEntry('Delivered', '${_summary['deliveredCount'] ?? 0}'),
          MapEntry('Pending', '${_summary['pendingDeliveryCount'] ?? 0}'),
        ],
        headers: headers,
        rows: data
            .map((o) => [
                  o['invoiceNumber']?.toString() ?? '-',
                  o['shopName']?.toString() ?? '-',
                  o['phone']?.toString() ?? '-',
                  o['sellerName']?.toString() ?? '-',
                  '${o['packetCount'] ?? 0}',
                  ReportFormatters.asDouble(o['finalAmount']).toStringAsFixed(0),
                  o['deliveryStatus']?.toString() ?? '-',
                  o['status']?.toString() ?? '-',
                  '${o['ageDays'] ?? 0}',
                ])
            .toList(),
        filename: 'sales_order_report.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'sales_order_report.csv',
        subject: 'Sales Order Report',
        headers: headers,
        rows: data
            .map((o) => [o['invoiceNumber'], o['shopName'], o['phone'], o['sellerName'], o['packetCount'], o['finalAmount'], o['deliveryStatus'], o['status'], o['ageDays']])
            .toList(),
      );
    }
  }

  Widget _buildEmployeeSummaryTab() {
    if (_employeeSummary.isEmpty) {
      return const Center(child: Text('No sales order summary found.'));
    }
    return RefreshIndicator(
      onRefresh: loadReport,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          ReportHeroSummaryCard(
            title: 'Total Sales Order Value',
            primaryValue: ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['totalOrderAmount'])),
            subtitle: '${_summary['employeeCount'] ?? _employeeSummary.length} Employees',
            metrics: [
              MapEntry('Total Orders', '${_summary['totalOrders'] ?? 0}'),
              MapEntry('Delivered', '${_summary['deliveredCount'] ?? 0}'),
              MapEntry('Pending', '${(_summary['pendingDeliveryCount'] ?? 0) + (_summary['outForDeliveryCount'] ?? 0)}'),
              MapEntry('Cancelled', '${_summary['cancelledCount'] ?? 0}'),
            ],
          ),
          const SizedBox(height: 12),
          ..._employeeSummary.map((emp) {
            final name = (emp['sellerName'] ?? 'Unknown').toString();
            final initials = name.trim().isNotEmpty
                ? name.trim().split(' ').take(2).map((w) => w.isNotEmpty ? w[0].toUpperCase() : '').join()
                : 'U';
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: Colors.brown.shade100,
                          child: Text(initials, style: TextStyle(fontWeight: FontWeight.bold, color: Colors.brown.shade800)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ReportBadge(text: '${emp['deliveredCount'] ?? 0} Delivered', color: Colors.green.shade700),
                        ReportBadge(text: '${emp['pendingCount'] ?? 0} Pending', color: Colors.orange.shade800),
                        if ((emp['outForDeliveryCount'] ?? 0) > 0)
                          ReportBadge(text: '${emp['outForDeliveryCount']} Out for Delivery', color: Colors.blue.shade700),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              Text('${emp['totalOrders'] ?? 0}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              Text('ORDERS', style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(ReportFormatters.inr.format(ReportFormatters.asDouble(emp['gstAmount'])),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              Text('EST. GST', style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(ReportFormatters.inr.format(ReportFormatters.asDouble(emp['avgOrderValue'])),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              Text('AVG RS.', style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.green.shade700,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('TOTAL AMOUNT', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold)),
                          Text(
                            ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(emp['totalAmount'])),
                            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildOrderDetailTab() {
    final orders = _filteredOrders;
    if (orders.isEmpty) {
      return const Center(child: Text('No sales orders match this status.'));
    }
    return RefreshIndicator(
      onRefresh: loadReport,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              Expanded(
                child: ReportKpiCard(
                  label: 'Delivered Orders',
                  value: '${_summary['deliveredCount'] ?? 0}',
                  subtext: 'Out of ${_summary['totalOrders'] ?? 0} total orders',
                  icon: Icons.local_shipping_outlined,
                  color: Colors.green.shade700,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ReportKpiCard(
                  label: 'Pending Delivery',
                  value: '${(_summary['pendingDeliveryCount'] ?? 0) + (_summary['outForDeliveryCount'] ?? 0)}',
                  subtext: 'Value: ${ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['pendingDeliveryValue']))}',
                  icon: Icons.hourglass_top,
                  color: Colors.orange.shade800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...orders.map((o) {
            final isCancelled = o['status'] == 'Cancelled';
            final isDelivered = o['deliveryStatus'] == 'Delivered';
            final phone = (o['phone'] ?? '').toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Row(
                  children: [
                    Expanded(child: Text('${o['invoiceNumber']} • ${o['shopName']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14))),
                    ReportBadge(
                      text: isCancelled ? 'CANCELLED' : (o['deliveryStatus']?.toString() ?? '-'),
                      color: isCancelled ? Colors.red : (isDelivered ? Colors.green.shade700 : Colors.orange.shade800),
                    ),
                  ],
                ),
                subtitle: Text(
                  isCancelled
                      ? 'Reason: ${o['cancelReason'] ?? 'N/A'}'
                      : '${phone.isNotEmpty ? '$phone • ' : ''}${o['sellerName']} • ${o['packetCount']} pkts • Age: ${o['ageDays']}d',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Text(ReportFormatters.inr.format(ReportFormatters.asDouble(o['finalAmount'])),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Sales Order Report'),
        backgroundColor: Colors.brown.shade700,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.picture_as_pdf), onPressed: () => _export(true)),
          IconButton(icon: const Icon(Icons.table_chart), onPressed: () => _export(false)),
          IconButton(icon: const Icon(Icons.refresh), onPressed: loadReport),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.people_outline, size: 18), text: 'Employee Summary'),
            Tab(icon: Icon(Icons.list_alt, size: 18), text: 'Order Detail'),
          ],
        ),
      ),
      body: Column(
        children: [
          ReportDateFilterBar(
            selectedPreset: selectedPreset,
            startDate: startDate,
            endDate: endDate,
            onPresetChanged: applyDatePreset,
            onPickCustomRange: pickCustomDateRange,
            extraFilter: DropdownButton<String>(
              value: _statusFilter,
              underline: const SizedBox.shrink(),
              items: const ['All', 'Delivered', 'Pending Delivery', 'Cancelled']
                  .map((v) => DropdownMenuItem(value: v, child: Text(v, style: const TextStyle(fontSize: 12))))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _statusFilter = v);
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ReportStateView(
              isLoading: _isLoading,
              error: _error,
              isEmpty: _orders.isEmpty,
              emptyMessage: 'No sales orders found in this period.',
              onRetry: loadReport,
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildEmployeeSummaryTab(),
                  _buildOrderDetailTab(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 9. PROFIT REPORT
// ============================================================================
class ProfitReportScreen extends StatefulWidget {
  const ProfitReportScreen({super.key});

  @override
  State<ProfitReportScreen> createState() => _ProfitReportScreenState();
}

class _ProfitReportScreenState extends State<ProfitReportScreen> with SingleTickerProviderStateMixin, ReportDateMixin {
  late TabController _tabCtrl;
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    initDatePreset('This Month');
    WidgetsBinding.instance.addPostFrameCallback((_) => loadReport());
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Future<void> loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.fetchSuperAdminReport('profit', startDate: startDate, endDate: endDate);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _data = Map<String, dynamic>.from(res['data'] ?? {});
      } else {
        _error = res['message']?.toString() ?? 'Failed to load Profit Report';
      }
    });
  }

  void _export(bool isPdf) {
    final products = (_data['byProduct'] as List?) ?? [];
    final headers = const ['Product', 'Units', 'Revenue', 'COGS', 'Profit', 'Margin %'];
    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'Profit & Margin Report',
        subtitle: currentDateRangeLabel,
        summaryItems: [
          MapEntry('Net Revenue', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['netRevenue']))),
          MapEntry('COGS', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalCogs']))),
          MapEntry('Gross Profit', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['grossProfit']))),
          MapEntry('Margin %', '${ReportFormatters.asDouble(_summary['marginPercent']).toStringAsFixed(1)}%'),
        ],
        headers: headers,
        rows: products
            .map((p) => [
                  '${p['productName']} (${p['packSize']})',
                  '${p['unitsSold'] ?? 0}',
                  ReportFormatters.asDouble(p['revenue']).toStringAsFixed(0),
                  ReportFormatters.asDouble(p['cogs']).toStringAsFixed(0),
                  ReportFormatters.asDouble(p['profit']).toStringAsFixed(0),
                  '${ReportFormatters.asDouble(p['marginPercent']).toStringAsFixed(1)}%',
                ])
            .toList(),
        filename: 'profit_report.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'profit_report.csv',
        subject: 'Profit Report',
        headers: headers,
        rows: products
            .map((p) => ['${p['productName']} (${p['packSize']})', p['unitsSold'], p['revenue'], p['cogs'], p['profit'], p['marginPercent']])
            .toList(),
      );
    }
  }

  Widget _buildList(List<dynamic> list, String nameKey, {String Function(dynamic item)? subtitleBuilder}) {
    if (list.isEmpty) {
      return const Center(child: Text('No profit entries in this period.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: list.length,
      itemBuilder: (_, idx) {
        final item = list[idx];
        final profit = ReportFormatters.asDouble(item['profit']);
        final margin = ReportFormatters.asDouble(item['marginPercent']);
        final isLow = margin < 10;
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Row(
              children: [
                Expanded(child: Text(item[nameKey]?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14))),
                ReportBadge(
                  text: '${margin.toStringAsFixed(1)}%',
                  color: profit < 0 ? Colors.red : (isLow ? Colors.orange.shade800 : Colors.green.shade700),
                ),
              ],
            ),
            subtitle: Text(
              subtitleBuilder != null
                  ? subtitleBuilder(item)
                  : 'Rev: ${ReportFormatters.inr.format(ReportFormatters.asDouble(item['revenue']))} • COGS: ${ReportFormatters.inr.format(ReportFormatters.asDouble(item['cogs']))}',
              style: const TextStyle(fontSize: 12),
            ),
            trailing: Text(
              ReportFormatters.inr.format(profit),
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: profit >= 0 ? Colors.green.shade800 : Colors.red.shade700),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final byProduct = (_data['byProduct'] as List?) ?? [];
    final byCategory = (_data['byCategory'] as List?) ?? [];
    final byEmployee = (_data['byEmployee'] as List?) ?? [];
    final grossProfit = ReportFormatters.asDouble(_summary['grossProfit']);

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Profit Report'),
        backgroundColor: Colors.green.shade900,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.picture_as_pdf), onPressed: () => _export(true)),
          IconButton(icon: const Icon(Icons.table_chart), onPressed: () => _export(false)),
          IconButton(icon: const Icon(Icons.refresh), onPressed: loadReport),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(text: 'By Product'),
            Tab(text: 'By Category'),
            Tab(text: 'By Employee'),
          ],
        ),
      ),
      body: Column(
        children: [
          ReportDateFilterBar(
            selectedPreset: selectedPreset,
            startDate: startDate,
            endDate: endDate,
            onPresetChanged: applyDatePreset,
            onPickCustomRange: pickCustomDateRange,
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Column(
              children: [
                ReportHeroSummaryCard(
                  title: 'Gross Sales Profit',
                  primaryValue: ReportFormatters.inrPrecise.format(grossProfit),
                  subtitle: '${ReportFormatters.asDouble(_summary['marginPercent']).toStringAsFixed(1)}% Margin',
                  gradientColors: grossProfit >= 0
                      ? [Colors.green.shade900, Colors.green.shade700]
                      : [Colors.red.shade900, Colors.red.shade700],
                  metrics: [
                    MapEntry('Net Revenue', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['netRevenue']))),
                    MapEntry('COGS', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalCogs']))),
                    MapEntry('Discounts', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalDiscount']))),
                  ],
                ),
                if (ReportFormatters.asInt(_summary['missingCostEntries']) > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Note: ${_summary['missingCostEntries']} sold line items have ₹0 costPrice configured in Product Catalog.',
                      style: TextStyle(fontSize: 11, color: Colors.orange.shade900),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ReportStateView(
              isLoading: _isLoading,
              error: _error,
              isEmpty: byProduct.isEmpty && byCategory.isEmpty,
              emptyMessage: 'No sales profit data found for this period.',
              onRetry: loadReport,
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildList(
                    byProduct,
                    'productName',
                    subtitleBuilder: (item) =>
                        '${item['packSize']} • ${item['unitsSold']} units • Rev: ${ReportFormatters.inr.format(ReportFormatters.asDouble(item['revenue']))} • Cost: ${ReportFormatters.inr.format(ReportFormatters.asDouble(item['cogs']))}',
                  ),
                  _buildList(byCategory, 'categoryName'),
                  _buildList(byEmployee, 'sellerName'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 10. GST REPORT (Tax Compliance & GSTR-1 Ready)
// ============================================================================
class GstReportScreen extends StatefulWidget {
  const GstReportScreen({super.key});

  @override
  State<GstReportScreen> createState() => _GstReportScreenState();
}

class _GstReportScreenState extends State<GstReportScreen> with SingleTickerProviderStateMixin, ReportDateMixin {
  late TabController _tabCtrl;
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    initDatePreset('This Month');
    WidgetsBinding.instance.addPostFrameCallback((_) => loadReport());
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Future<void> loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.fetchSuperAdminReport('gst', startDate: startDate, endDate: endDate);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _data = Map<String, dynamic>.from(res['data'] ?? {});
      } else {
        _error = res['message']?.toString() ?? 'Failed to load GST Report';
      }
    });
  }

  void _export(bool isPdf) {
    final invoices = (_data['invoices'] as List?) ?? [];
    final headers = const ['Invoice #', 'Date', 'Shop', 'GSTIN', 'Taxable', 'CGST', 'SGST', 'Total GST', 'Invoice Total'];
    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'GST Tax Summary Report',
        subtitle: '$currentDateRangeLabel (${_summary['basis'] ?? 'Inclusive'})',
        summaryItems: [
          MapEntry('Invoices', '${_summary['invoiceCount'] ?? 0} (B2B: ${_summary['b2bInvoices'] ?? 0})'),
          MapEntry('Taxable', ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['taxableValue']))),
          MapEntry('CGST + SGST', '${ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['cgst']))} + ${ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['sgst']))}'),
          MapEntry('Total GST', ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['totalGst']))),
        ],
        headers: headers,
        rows: invoices
            .map((i) => [
                  i['invoiceNumber']?.toString() ?? '-',
                  ReportFormatters.formatDateStr(i['dateTime']),
                  i['shopName']?.toString() ?? '-',
                  i['gstNumber']?.toString() ?? '-',
                  ReportFormatters.asDouble(i['taxableValue']).toStringAsFixed(2),
                  ReportFormatters.asDouble(i['cgst']).toStringAsFixed(2),
                  ReportFormatters.asDouble(i['sgst']).toStringAsFixed(2),
                  ReportFormatters.asDouble(i['totalGst']).toStringAsFixed(2),
                  ReportFormatters.asDouble(i['invoiceTotal']).toStringAsFixed(2),
                ])
            .toList(),
        filename: 'gst_report.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'gst_report.csv',
        subject: 'Captain Masala GST Report',
        headers: headers,
        rows: invoices
            .map((i) => [
                  i['invoiceNumber'],
                  i['dateTime'],
                  i['shopName'],
                  i['gstNumber'],
                  i['taxableValue'],
                  i['cgst'],
                  i['sgst'],
                  i['totalGst'],
                  i['invoiceTotal'],
                ])
            .toList(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hsnSummary = (_data['hsnSummary'] as List?) ?? [];
    final invoices = (_data['invoices'] as List?) ?? [];

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('GST Report'),
        backgroundColor: Colors.blueGrey.shade800,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.picture_as_pdf), onPressed: () => _export(true)),
          IconButton(icon: const Icon(Icons.table_chart), onPressed: () => _export(false)),
          IconButton(icon: const Icon(Icons.refresh), onPressed: loadReport),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(text: 'HSN / Rate Summary'),
            Tab(text: 'Invoice Ledger'),
          ],
        ),
      ),
      body: Column(
        children: [
          ReportDateFilterBar(
            selectedPreset: selectedPreset,
            startDate: startDate,
            endDate: endDate,
            onPresetChanged: applyDatePreset,
            onPickCustomRange: pickCustomDateRange,
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: ReportHeroSummaryCard(
              title: 'Total GST Output',
              primaryValue: ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['totalGst'])),
              subtitle: '${_summary['invoiceCount'] ?? 0} bills (${_summary['b2bInvoices'] ?? 0} B2B)',
              gradientColors: [Colors.blueGrey.shade900, Colors.blueGrey.shade700],
              metrics: [
                MapEntry('Taxable', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['taxableValue']))),
                MapEntry('CGST', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['cgst']))),
                MapEntry('SGST', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['sgst']))),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ReportStateView(
              isLoading: _isLoading,
              error: _error,
              isEmpty: invoices.isEmpty,
              emptyMessage: 'No taxable sales found for this period.',
              onRetry: loadReport,
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: hsnSummary.length,
                    itemBuilder: (_, idx) {
                      final h = hsnSummary[idx];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('HSN ${h['hsnCode']} • GST ${h['gstRate']}%',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                  Text(ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(h['invoiceTotal'])),
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                ],
                              ),
                              const Divider(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('Taxable: ${ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(h['taxableValue']))}',
                                      style: const TextStyle(fontSize: 12)),
                                  Text('CGST: ${ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(h['cgst']))}',
                                      style: const TextStyle(fontSize: 12)),
                                  Text('SGST: ${ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(h['sgst']))}',
                                      style: const TextStyle(fontSize: 12)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: invoices.length,
                    itemBuilder: (_, idx) {
                      final inv = invoices[idx];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Row(
                            children: [
                              Expanded(child: Text('${inv['invoiceNumber']} • ${inv['shopName']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                              if (inv['isB2B'] == true) ReportBadge(text: 'B2B', color: Colors.indigo.shade700),
                            ],
                          ),
                          subtitle: Text(
                            'GSTIN: ${inv['gstNumber']}\nTaxable: ${ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(inv['taxableValue']))} • GST: ${ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(inv['totalGst']))}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: Text(
                            ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(inv['invoiceTotal'])),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
