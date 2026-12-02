import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/database_service.dart';
import '../../core/theme.dart';
import 'widgets/report_shared_widgets.dart';

// ============================================================================
// 1. DAY-END REPORT (EOD Closing Summary)
// ============================================================================
class DayEndReportScreen extends StatefulWidget {
  const DayEndReportScreen({super.key});

  @override
  State<DayEndReportScreen> createState() => _DayEndReportScreenState();
}

class _DayEndReportScreenState extends State<DayEndReportScreen> with ReportDateMixin {
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    initDatePreset('Today');
    WidgetsBinding.instance.addPostFrameCallback((_) => loadReport());
  }

  @override
  Future<void> loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.fetchSuperAdminReport(
      'day-end',
      startDate: startDate,
      endDate: endDate,
    );
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _data = Map<String, dynamic>.from(res['data'] ?? {});
      } else {
        _error = res['message']?.toString() ?? 'Failed to load Day-End Report';
      }
    });
  }

  void _export(bool isPdf) {
    final payments = (_data['paymentBreakdown'] as List?) ?? [];
    final bills = (_data['recentBills'] as List?) ?? [];
    final summaryEntries = [
      MapEntry('Period', (_summary['dateLabel'] ?? currentDateRangeLabel).toString()),
      MapEntry('Active Bills', '${_summary['totalBills'] ?? 0}'),
      MapEntry('Cancelled Bills', '${_summary['cancelledBills'] ?? 0}'),
      MapEntry('Gross Sales', ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['grossSales']))),
      MapEntry('Discount', ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['totalDiscount']))),
      MapEntry('Net Sales', ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['netSales']))),
      MapEntry('Collected', ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['collectedAmount']))),
      MapEntry('Pending Credit', ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(_summary['pendingAmount']))),
    ];

    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'Day-End Closing Report',
        subtitle: currentDateRangeLabel,
        summaryItems: summaryEntries,
        headers: const ['Mode / Invoice', 'Details', 'Status', 'Amount (Rs)'],
        rows: [
          ...payments.map((p) => [
                p['mode']?.toString() ?? '-',
                '${p['count'] ?? 0} bills',
                'Collected: ${ReportFormatters.asDouble(p['collectedAmount']).toStringAsFixed(2)}',
                ReportFormatters.asDouble(p['billedAmount']).toStringAsFixed(2),
              ]),
          ...bills.map((b) => [
                b['invoiceNumber']?.toString() ?? '-',
                '${b['shopName'] ?? '-'} (${b['sellerName'] ?? '-'})',
                '${b['paymentStatus'] ?? '-'} / ${b['status'] ?? 'Active'}',
                ReportFormatters.asDouble(b['finalAmount']).toStringAsFixed(2),
              ]),
        ],
        filename: 'day_end_report.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'day_end_report.csv',
        subject: 'Captain Masala Day-End Report',
        headers: const ['Invoice No', 'Shop', 'Seller', 'Payment Status', 'Method', 'Delivery', 'Status', 'Net Amount'],
        rows: bills
            .map((b) => [
                  b['invoiceNumber'],
                  b['shopName'],
                  b['sellerName'],
                  b['paymentStatus'],
                  b['paymentMethod'],
                  b['deliveryStatus'],
                  b['status'],
                  b['finalAmount'],
                ])
            .toList(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final payments = (_data['paymentBreakdown'] as List?) ?? [];
    final deliveries = (_data['deliveryBreakdown'] as List?) ?? [];
    final topProducts = (_data['topProducts'] as List?) ?? [];
    final topEmployees = (_data['topEmployees'] as List?) ?? [];

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Day-End Report'),
        backgroundColor: Colors.green.shade800,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.picture_as_pdf), onPressed: () => _export(true), tooltip: 'Export PDF'),
          IconButton(icon: const Icon(Icons.table_chart), onPressed: () => _export(false), tooltip: 'Export CSV'),
          IconButton(icon: const Icon(Icons.refresh), onPressed: loadReport, tooltip: 'Refresh'),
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
            includeAllTime: false,
          ),
          const Divider(height: 1),
          Expanded(
            child: ReportStateView(
              isLoading: _isLoading,
              error: _error,
              isEmpty: false,
              emptyMessage: 'No sales recorded for this day.',
              onRetry: loadReport,
              child: RefreshIndicator(
                onRefresh: loadReport,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Net Sales',
                            value: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['netSales'])),
                            subtext: '${_summary['totalBills'] ?? 0} active bills',
                            icon: Icons.point_of_sale,
                            color: Colors.green.shade800,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Collected',
                            value: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['collectedAmount'])),
                            subtext: '${ReportFormatters.asDouble(_summary['collectionRate']).toStringAsFixed(1)}% rate',
                            icon: Icons.account_balance_wallet,
                            color: Colors.teal.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Pending Credit',
                            value: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['pendingAmount'])),
                            subtext: 'Discounts: ${ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalDiscount']))}',
                            icon: Icons.pending_actions,
                            color: Colors.orange.shade800,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Cancelled',
                            value: '${_summary['cancelledBills'] ?? 0} bills',
                            subtext: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['cancelledAmount'])),
                            icon: Icons.cancel_outlined,
                            color: Colors.red.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const Text('Payment & Collection Split', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 8),
                    if (payments.isEmpty)
                      const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No payment activity recorded.')))
                    else
                      ...payments.map((p) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: Colors.green.shade50,
                                child: Icon(Icons.payments_outlined, color: Colors.green.shade800, size: 20),
                              ),
                              title: Text(p['mode']?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text('${p['count']} bills • Pending: ${ReportFormatters.inr.format(ReportFormatters.asDouble(p['pendingAmount']))}'),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    ReportFormatters.inr.format(ReportFormatters.asDouble(p['collectedAmount'])),
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.green.shade800),
                                  ),
                                  Text('Collected', style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                                ],
                              ),
                            ),
                          )),
                    const SizedBox(height: 16),
                    const Text('Delivery Status Summary', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 8),
                    if (deliveries.isEmpty)
                      const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No delivery activity recorded.')))
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: deliveries.map((d) {
                          final status = d['status']?.toString() ?? 'Unknown';
                          final isDelivered = status == 'Delivered';
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: isDelivered ? Colors.green.shade200 : Colors.orange.shade200),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(status, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: isDelivered ? Colors.green.shade800 : Colors.orange.shade800)),
                                Text('${d['count']} orders • ${ReportFormatters.inr.format(ReportFormatters.asDouble(d['amount']))}',
                                    style: const TextStyle(fontSize: 12)),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    if (topProducts.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text('Top Selling Products', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 8),
                      ...topProducts.map((tp) => Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              title: Text('${tp['productName']} (${tp['packSize']})', style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text('${ReportFormatters.asInt(tp['quantity'])} packets sold'),
                              trailing: Text(ReportFormatters.inr.format(ReportFormatters.asDouble(tp['revenue'])),
                                  style: const TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          )),
                    ],
                    if (topEmployees.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text('Personnel Performance', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 8),
                      ...topEmployees.map((emp) => Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              leading: const CircleAvatar(radius: 16, child: Icon(Icons.person, size: 16)),
                              title: Text(emp['sellerName']?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text('${emp['bills']} bills • Collected: ${ReportFormatters.inr.format(ReportFormatters.asDouble(emp['collected']))}'),
                              trailing: Text(ReportFormatters.inr.format(ReportFormatters.asDouble(emp['revenue'])),
                                  style: const TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          )),
                    ],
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
// 2. DATEWISE SALES REPORT
// ============================================================================
class DatewiseSalesReportScreen extends StatefulWidget {
  const DatewiseSalesReportScreen({super.key});

  @override
  State<DatewiseSalesReportScreen> createState() => _DatewiseSalesReportScreenState();
}

class _DatewiseSalesReportScreenState extends State<DatewiseSalesReportScreen> with ReportDateMixin {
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
    final res = await db.fetchSuperAdminReport('datewise', startDate: startDate, endDate: endDate);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _rows = List<dynamic>.from(res['data'] ?? []);
      } else {
        _error = res['message']?.toString() ?? 'Failed to load Datewise Sales Report';
      }
    });
  }

  void _export(bool isPdf) {
    final headers = const ['Date', 'Bills', 'Packets', 'Gross', 'Discount', 'Net Sales', 'Collected', 'Pending'];
    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'Datewise Sales Report',
        subtitle: currentDateRangeLabel,
        summaryItems: [
          MapEntry('Days', '${_summary['daysCount'] ?? 0}'),
          MapEntry('Total Bills', '${_summary['totalBills'] ?? 0}'),
          MapEntry('Net Revenue', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalNet']))),
          MapEntry('Avg / Day', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['averageDailySales']))),
        ],
        headers: headers,
        rows: _rows
            .map((r) => [
                  r['date']?.toString() ?? '',
                  '${r['billCount'] ?? 0}',
                  '${r['packetsSold'] ?? 0}',
                  ReportFormatters.asDouble(r['grossAmount']).toStringAsFixed(0),
                  ReportFormatters.asDouble(r['discount']).toStringAsFixed(0),
                  ReportFormatters.asDouble(r['netAmount']).toStringAsFixed(0),
                  ReportFormatters.asDouble(r['collected']).toStringAsFixed(0),
                  ReportFormatters.asDouble(r['pending']).toStringAsFixed(0),
                ])
            .toList(),
        filename: 'datewise_sales_report.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'datewise_sales_report.csv',
        subject: 'Datewise Sales Report',
        headers: headers,
        rows: _rows
            .map((r) => [r['date'], r['billCount'], r['packetsSold'], r['grossAmount'], r['discount'], r['netAmount'], r['collected'], r['pending']])
            .toList(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final chartRows = _rows.take(10).toList().reversed.toList();
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Datewise Sales'),
        backgroundColor: Colors.indigo.shade800,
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
              emptyMessage: 'No sales recorded in the selected date range.',
              onRetry: loadReport,
              child: RefreshIndicator(
                onRefresh: loadReport,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Total Net Revenue',
                            value: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalNet'])),
                            subtext: '${_summary['totalBills'] ?? 0} bills in ${_summary['daysCount'] ?? 0} days',
                            icon: Icons.trending_up,
                            color: Colors.indigo.shade800,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Daily Average',
                            value: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['averageDailySales'])),
                            subtext: 'Pending: ${ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalPending']))}',
                            icon: Icons.calendar_today,
                            color: Colors.teal.shade700,
                          ),
                        ),
                      ],
                    ),
                    if (chartRows.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Daily Revenue Trend', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 170,
                                child: BarChart(
                                  BarChartData(
                                    borderData: FlBorderData(show: false),
                                    gridData: const FlGridData(show: true, drawVerticalLine: false),
                                    titlesData: FlTitlesData(
                                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                      leftTitles: AxisTitles(
                                        sideTitles: SideTitles(
                                          showTitles: true,
                                          reservedSize: 42,
                                          getTitlesWidget: (val, _) => Text(
                                            val >= 1000 ? '${(val / 1000).toStringAsFixed(0)}k' : val.toStringAsFixed(0),
                                            style: const TextStyle(fontSize: 9, color: Colors.grey),
                                          ),
                                        ),
                                      ),
                                      bottomTitles: AxisTitles(
                                        sideTitles: SideTitles(
                                          showTitles: true,
                                          getTitlesWidget: (val, _) {
                                            final idx = val.toInt();
                                            if (idx < 0 || idx >= chartRows.length) return const SizedBox.shrink();
                                            final d = (chartRows[idx]['date'] ?? '').toString();
                                            final short = d.length >= 10 ? d.substring(5) : d;
                                            return Padding(
                                              padding: const EdgeInsets.only(top: 4),
                                              child: Text(short, style: const TextStyle(fontSize: 9)),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                    barGroups: List.generate(chartRows.length, (i) {
                                      return BarChartGroupData(
                                        x: i,
                                        barRods: [
                                          BarChartRodData(
                                            toY: ReportFormatters.asDouble(chartRows[i]['netAmount']),
                                            color: Colors.indigo.shade700,
                                            width: 14,
                                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                          ),
                                        ],
                                      );
                                    }),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Text('Daily Breakdown (Tap date to view bills)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    ..._rows.map((row) {
                      final dateStr = row['date']?.toString() ?? '';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          onTap: () {
                            final dt = DateTime.tryParse(dateStr);
                            if (dt != null) {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => BillWiseSalesReportScreen(
                                    initialPreset: 'Custom',
                                    initialStartDate: dt,
                                    initialEndDate: dt,
                                    customTitle: 'Bills on $dateStr',
                                  ),
                                ),
                              );
                            }
                          },
                          title: Text(ReportFormatters.formatDayKey(dateStr), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          subtitle: Text('${row['billCount']} bills • ${row['packetsSold']} pkts • Collected: ${ReportFormatters.inr.format(ReportFormatters.asDouble(row['collected']))}'),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(ReportFormatters.inr.format(ReportFormatters.asDouble(row['netAmount'])),
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.indigo.shade800)),
                              if (ReportFormatters.asDouble(row['pending']) > 0)
                                Text('Due: ${ReportFormatters.inr.format(ReportFormatters.asDouble(row['pending']))}',
                                    style: TextStyle(fontSize: 10, color: Colors.orange.shade800)),
                            ],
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
// 3. BILL WISE SALES REPORT (Invoice Register)
// ============================================================================
class BillWiseSalesReportScreen extends StatefulWidget {
  final String? initialPreset;
  final DateTime? initialStartDate;
  final DateTime? initialEndDate;
  final String? sellerIdFilter;
  final String? customerIdFilter;
  final String? customTitle;

  const BillWiseSalesReportScreen({
    super.key,
    this.initialPreset,
    this.initialStartDate,
    this.initialEndDate,
    this.sellerIdFilter,
    this.customerIdFilter,
    this.customTitle,
  });

  @override
  State<BillWiseSalesReportScreen> createState() => _BillWiseSalesReportScreenState();
}

class _BillWiseSalesReportScreenState extends State<BillWiseSalesReportScreen> with ReportDateMixin {
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  List<dynamic> _bills = [];
  String _paymentFilter = 'All';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.initialStartDate != null && widget.initialEndDate != null) {
      selectedPreset = widget.initialPreset ?? 'Custom';
      startDate = widget.initialStartDate;
      endDate = widget.initialEndDate;
    } else {
      initDatePreset(widget.initialPreset ?? 'This Month');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => loadReport());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Future<void> loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final db = Provider.of<DatabaseService>(context, listen: false);
    final extra = <String, String>{
      if (_paymentFilter != 'All') 'paymentStatus': _paymentFilter,
      if (_searchCtrl.text.trim().isNotEmpty) 'search': _searchCtrl.text.trim(),
      if (widget.sellerIdFilter != null) 'sellerId': widget.sellerIdFilter!,
      if (widget.customerIdFilter != null) 'customerId': widget.customerIdFilter!,
    };
    final res = await db.fetchSuperAdminReport('bill-wise', startDate: startDate, endDate: endDate, extraParams: extra);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _bills = List<dynamic>.from(res['data'] ?? []);
      } else {
        _error = res['message']?.toString() ?? 'Failed to load Bill Wise Sales Report';
      }
    });
  }

  void _showBillItemsSheet(Map<String, dynamic> bill) {
    final items = (bill['items'] as List?) ?? [];
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(bill['invoiceNumber']?.toString() ?? 'Invoice', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ReportBadge(
                  text: bill['status'] == 'Cancelled' ? 'CANCELLED' : (bill['paymentStatus']?.toString() ?? 'Paid'),
                  color: bill['status'] == 'Cancelled'
                      ? Colors.red
                      : (bill['paymentStatus'] == 'Paid' ? Colors.green.shade700 : Colors.orange.shade800),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('${bill['shopName']} • Seller: ${bill['sellerName']}', style: TextStyle(color: Colors.grey.shade700)),
            Text(ReportFormatters.formatDateStr(bill['dateTime']), style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            const Divider(height: 20),
            ...items.map((i) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Text('${i['productName']} (${i['packSize']}) x ${ReportFormatters.asInt(i['quantity'])}')),
                      Text(ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(i['totalAmount'])),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                )),
            const Divider(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Net Bill Amount', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                Text(ReportFormatters.inrPrecise.format(ReportFormatters.asDouble(bill['finalAmount'])),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: AppColors.primaryRed)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _export(bool isPdf) {
    final headers = const ['Invoice #', 'Date', 'Shop', 'Seller', 'Payment', 'Status', 'Net (Rs)'];
    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'Bill Wise Sales Report',
        subtitle: currentDateRangeLabel,
        summaryItems: [
          MapEntry('Bills', '${_summary['activeBills'] ?? 0}'),
          MapEntry('Net Sales', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['netTotal']))),
          MapEntry('Collected', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['collectedTotal']))),
          MapEntry('Pending', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['pendingTotal']))),
        ],
        headers: headers,
        rows: _bills
            .map((b) => [
                  b['invoiceNumber']?.toString() ?? '-',
                  ReportFormatters.formatDateStr(b['dateTime']),
                  b['shopName']?.toString() ?? '-',
                  b['sellerName']?.toString() ?? '-',
                  b['paymentStatus']?.toString() ?? '-',
                  b['status']?.toString() ?? 'Active',
                  ReportFormatters.asDouble(b['finalAmount']).toStringAsFixed(0),
                ])
            .toList(),
        filename: 'bill_wise_sales.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'bill_wise_sales.csv',
        subject: 'Bill Wise Sales Report',
        headers: headers,
        rows: _bills
            .map((b) => [b['invoiceNumber'], b['dateTime'], b['shopName'], b['sellerName'], b['paymentStatus'], b['status'], b['finalAmount']])
            .toList(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: Text(widget.customTitle ?? 'Bill Wise Sales'),
        backgroundColor: AppColors.primaryRed,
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
            searchController: _searchCtrl,
            searchHint: 'Search invoice #, shop, customer or seller...',
            onSearchChanged: (_) => loadReport(),
            extraFilter: DropdownButton<String>(
              value: _paymentFilter,
              underline: const SizedBox.shrink(),
              items: const ['All', 'Paid', 'Prepaid', 'Pending']
                  .map((v) => DropdownMenuItem(value: v, child: Text(v, style: const TextStyle(fontSize: 12))))
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() => _paymentFilter = val);
                loadReport();
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ReportStateView(
              isLoading: _isLoading,
              error: _error,
              isEmpty: _bills.isEmpty,
              emptyMessage: 'No bills match your filters.',
              onRetry: loadReport,
              child: RefreshIndicator(
                onRefresh: loadReport,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Net Total',
                            value: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['netTotal'])),
                            subtext: '${_summary['activeBills'] ?? 0} active / ${_summary['cancelledBills'] ?? 0} cancelled',
                            icon: Icons.receipt_long,
                            color: AppColors.primaryRed,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Collected / Pending',
                            value: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['collectedTotal'])),
                            subtext: 'Due: ${ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['pendingTotal']))}',
                            icon: Icons.payments_outlined,
                            color: Colors.green.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ..._bills.map((b) {
                      final isCancelled = b['status'] == 'Cancelled';
                      final isPaid = b['paymentStatus'] == 'Paid';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          onTap: () => _showBillItemsSheet(Map<String, dynamic>.from(b)),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${b['invoiceNumber']} • ${b['shopName']}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    decoration: isCancelled ? TextDecoration.lineThrough : null,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ReportBadge(
                                text: isCancelled ? 'CANCELLED' : (b['paymentStatus']?.toString() ?? '-'),
                                color: isCancelled ? Colors.red : (isPaid ? Colors.green.shade700 : Colors.orange.shade800),
                              ),
                            ],
                          ),
                          subtitle: Text('${b['sellerName']} • ${b['packetCount']} pkts • ${ReportFormatters.formatDateStr(b['dateTime'])}',
                              style: const TextStyle(fontSize: 12)),
                          trailing: Text(
                            ReportFormatters.inr.format(ReportFormatters.asDouble(b['finalAmount'])),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: isCancelled ? Colors.grey : AppColors.textDark,
                            ),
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
// 4. CUSTOMERWISE SALES REPORT
// ============================================================================
class CustomerWiseSalesReportScreen extends StatefulWidget {
  const CustomerWiseSalesReportScreen({super.key});

  @override
  State<CustomerWiseSalesReportScreen> createState() => _CustomerWiseSalesReportScreenState();
}

class _CustomerWiseSalesReportScreenState extends State<CustomerWiseSalesReportScreen> with ReportDateMixin {
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  List<dynamic> _rows = [];
  String _sortBy = 'Spend';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    initDatePreset('This Month');
    WidgetsBinding.instance.addPostFrameCallback((_) => loadReport());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Future<void> loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.fetchSuperAdminReport('customer-wise', startDate: startDate, endDate: endDate);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _rows = List<dynamic>.from(res['data'] ?? []);
      } else {
        _error = res['message']?.toString() ?? 'Failed to load Customerwise Sales';
      }
    });
  }

  List<dynamic> get _filteredRows {
    final q = _searchCtrl.text.trim().toLowerCase();
    final list = _rows.where((r) {
      if (q.isEmpty) return true;
      return (r['shopName'] ?? '').toString().toLowerCase().contains(q) ||
          (r['customerName'] ?? '').toString().toLowerCase().contains(q) ||
          (r['city'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    list.sort((a, b) {
      if (_sortBy == 'Credit') {
        return ReportFormatters.asDouble(b['outstanding']).compareTo(ReportFormatters.asDouble(a['outstanding']));
      } else if (_sortBy == 'Orders') {
        return ReportFormatters.asInt(b['orderCount']).compareTo(ReportFormatters.asInt(a['orderCount']));
      }
      return ReportFormatters.asDouble(b['totalSpend']).compareTo(ReportFormatters.asDouble(a['totalSpend']));
    });
    return list;
  }

  void _export(bool isPdf) {
    final data = _filteredRows;
    final headers = const ['Shop Name', 'City', 'Orders', 'Total Spend', 'Collected', 'Outstanding'];
    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'Customerwise Sales Report',
        subtitle: currentDateRangeLabel,
        summaryItems: [
          MapEntry('Active Shops', '${_summary['activeCustomers'] ?? 0}'),
          MapEntry('Total Revenue', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalSpend']))),
          MapEntry('Outstanding', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalOutstanding']))),
        ],
        headers: headers,
        rows: data
            .map((r) => [
                  r['shopName']?.toString() ?? '-',
                  r['city']?.toString() ?? '-',
                  '${r['orderCount'] ?? 0}',
                  ReportFormatters.asDouble(r['totalSpend']).toStringAsFixed(0),
                  ReportFormatters.asDouble(r['collected']).toStringAsFixed(0),
                  ReportFormatters.asDouble(r['outstanding']).toStringAsFixed(0),
                ])
            .toList(),
        filename: 'customerwise_sales.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'customerwise_sales.csv',
        subject: 'Customerwise Sales Report',
        headers: headers,
        rows: data.map((r) => [r['shopName'], r['city'], r['orderCount'], r['totalSpend'], r['collected'], r['outstanding']]).toList(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filteredRows;
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Customerwise Sales'),
        backgroundColor: Colors.teal.shade800,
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
            searchController: _searchCtrl,
            searchHint: 'Search shop, owner, or city...',
            onSearchChanged: (_) => setState(() {}),
            extraFilter: DropdownButton<String>(
              value: _sortBy,
              underline: const SizedBox.shrink(),
              items: const ['Spend', 'Credit', 'Orders']
                  .map((v) => DropdownMenuItem(value: v, child: Text('Sort: $v', style: const TextStyle(fontSize: 12))))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _sortBy = v);
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ReportStateView(
              isLoading: _isLoading,
              error: _error,
              isEmpty: rows.isEmpty,
              emptyMessage: 'No customer sales found.',
              onRetry: loadReport,
              child: RefreshIndicator(
                onRefresh: loadReport,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Active Shops',
                            value: '${_summary['activeCustomers'] ?? 0}',
                            subtext: '${_summary['totalOrders'] ?? 0} total orders',
                            icon: Icons.store,
                            color: Colors.teal.shade800,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Total Spend / Due',
                            value: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalSpend'])),
                            subtext: 'Due: ${ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalOutstanding']))}',
                            icon: Icons.account_balance,
                            color: Colors.orange.shade800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...rows.map((r) {
                      final due = ReportFormatters.asDouble(r['outstanding']);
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
                                  customerIdFilter: r['customerId']?.toString(),
                                  customTitle: '${r['shopName']} Bills',
                                ),
                              ),
                            );
                          },
                          title: Text(r['shopName']?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text('${r['city']} • ${r['orderCount']} orders • Avg: ${ReportFormatters.inr.format(ReportFormatters.asDouble(r['avgOrderValue']))}',
                              style: const TextStyle(fontSize: 12)),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(ReportFormatters.inr.format(ReportFormatters.asDouble(r['totalSpend'])),
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.teal.shade900)),
                              if (due > 0)
                                Text('Due: ${ReportFormatters.inr.format(due)}', style: TextStyle(fontSize: 10, color: Colors.red.shade700, fontWeight: FontWeight.bold)),
                            ],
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
// 5. PRODUCTWISE SALES REPORT
// ============================================================================
class ProductWiseSalesReportScreen extends StatefulWidget {
  const ProductWiseSalesReportScreen({super.key});

  @override
  State<ProductWiseSalesReportScreen> createState() => _ProductWiseSalesReportScreenState();
}

class _ProductWiseSalesReportScreenState extends State<ProductWiseSalesReportScreen> with ReportDateMixin {
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  List<dynamic> _rows = [];
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    initDatePreset('This Month');
    WidgetsBinding.instance.addPostFrameCallback((_) => loadReport());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Future<void> loadReport() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final db = Provider.of<DatabaseService>(context, listen: false);
    final res = await db.fetchSuperAdminReport('product-wise', startDate: startDate, endDate: endDate);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res['success'] == true) {
        _summary = Map<String, dynamic>.from(res['summary'] ?? {});
        _rows = List<dynamic>.from(res['data'] ?? []);
      } else {
        _error = res['message']?.toString() ?? 'Failed to load Productwise Sales';
      }
    });
  }

  List<dynamic> get _filteredRows {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return _rows;
    return _rows.where((r) => (r['productName'] ?? '').toString().toLowerCase().contains(q) || (r['packSize'] ?? '').toString().toLowerCase().contains(q)).toList();
  }

  void _export(bool isPdf) {
    final data = _filteredRows;
    final headers = const ['Product', 'Pack Size', 'Packets', 'Weight (kg)', 'Revenue', 'Share %', 'Stock Left'];
    if (isPdf) {
      ReportExportHelper.exportPdf(
        context,
        title: 'Productwise Sales Report',
        subtitle: currentDateRangeLabel,
        summaryItems: [
          MapEntry('SKUs Sold', '${_summary['skuCount'] ?? 0}'),
          MapEntry('Packets', '${_summary['totalPackets'] ?? 0}'),
          MapEntry('Weight', '${ReportFormatters.asDouble(_summary['totalWeightKg']).toStringAsFixed(1)} kg'),
          MapEntry('Revenue', ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalRevenue']))),
        ],
        headers: headers,
        rows: data
            .map((r) => [
                  r['productName']?.toString() ?? '-',
                  r['packSize']?.toString() ?? '-',
                  '${r['packetsSold'] ?? 0}',
                  ReportFormatters.asDouble(r['weightKg']).toStringAsFixed(1),
                  ReportFormatters.asDouble(r['netRevenue']).toStringAsFixed(0),
                  '${ReportFormatters.asDouble(r['sharePercent']).toStringAsFixed(1)}%',
                  '${r['remainingStock'] ?? 0}',
                ])
            .toList(),
        filename: 'productwise_sales.pdf',
      );
    } else {
      ReportExportHelper.exportCsv(
        context,
        filename: 'productwise_sales.csv',
        subject: 'Productwise Sales Report',
        headers: headers,
        rows: data
            .map((r) => [r['productName'], r['packSize'], r['packetsSold'], r['weightKg'], r['netRevenue'], r['sharePercent'], r['remainingStock']])
            .toList(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filteredRows;
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Productwise Sales'),
        backgroundColor: Colors.deepPurple.shade700,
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
            searchController: _searchCtrl,
            searchHint: 'Search product or pack size...',
            onSearchChanged: (_) => setState(() {}),
          ),
          const Divider(height: 1),
          Expanded(
            child: ReportStateView(
              isLoading: _isLoading,
              error: _error,
              isEmpty: rows.isEmpty,
              emptyMessage: 'No product sales data found.',
              onRetry: loadReport,
              child: RefreshIndicator(
                onRefresh: loadReport,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Total Packets / Kg',
                            value: '${_summary['totalPackets'] ?? 0} pkts',
                            subtext: '${ReportFormatters.asDouble(_summary['totalWeightKg']).toStringAsFixed(1)} kg across ${_summary['skuCount'] ?? 0} SKUs',
                            icon: Icons.inventory_2_outlined,
                            color: Colors.deepPurple.shade700,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ReportKpiCard(
                            label: 'Net Product Revenue',
                            value: ReportFormatters.inr.format(ReportFormatters.asDouble(_summary['totalRevenue'])),
                            subtext: 'Pro-rata after discounts',
                            icon: Icons.currency_rupee,
                            color: Colors.green.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...rows.map((r) {
                      final share = ReportFormatters.asDouble(r['sharePercent']);
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text('${r['productName']} (${r['packSize']})',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  ),
                                  Text(ReportFormatters.inr.format(ReportFormatters.asDouble(r['netRevenue'])),
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.deepPurple.shade800)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              LinearProgressIndicator(
                                value: (share / 100).clamp(0.0, 1.0),
                                minHeight: 5,
                                backgroundColor: Colors.grey.shade200,
                                valueColor: AlwaysStoppedAnimation(Colors.deepPurple.shade600),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('${r['packetsSold']} pkts (${ReportFormatters.asDouble(r['weightKg']).toStringAsFixed(1)} kg)',
                                      style: const TextStyle(fontSize: 12)),
                                  Text('${share.toStringAsFixed(1)}% share • Stock: ${r['remainingStock']} pkts',
                                      style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
                                ],
                              ),
                            ],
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
