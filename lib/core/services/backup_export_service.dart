import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../theme.dart';
import '../utils/file_export_helper.dart';
import 'database_service.dart';

class BackupExportService {
  static String _stamp() => DateFormat('yyyyMMdd_HHmm').format(DateTime.now());

  static Future<void> showBackupDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        bool isExporting = false;
        String? statusText;
        String? errorText;

        return StatefulBuilder(
          builder: (ctx, setState) {
            Future<void> runExport(bool asExcel) async {
              setState(() {
                isExporting = true;
                errorText = null;
                statusText = asExcel
                    ? 'Preparing Excel business backup...'
                    : 'Downloading full database snapshot...';
              });
              try {
                final db = Provider.of<DatabaseService>(context, listen: false);
                if (asExcel) {
                  await _exportExcelWorkbook(ctx, db);
                  if (ctx.mounted) {
                    setState(() {
                      isExporting = false;
                      statusText = 'Excel backup ready!';
                    });
                  }
                } else {
                  final counts = await _exportFullJsonBackup(ctx, db);
                  final total = counts.values.fold<int>(0, (a, b) => a + b);
                  if (ctx.mounted) {
                    setState(() {
                      isExporting = false;
                      statusText = 'Full JSON backup exported ($total records).';
                    });
                  }
                }
              } catch (e) {
                if (ctx.mounted) {
                  setState(() {
                    isExporting = false;
                    statusText = null;
                    errorText = e.toString().replaceFirst('Exception: ', '');
                  });
                }
              }
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.indigo.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.cloud_download_outlined, color: Colors.indigo.shade700),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Data Backup',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Download a copy of your business data for safekeeping or accounting.',
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                    ),
                    const SizedBox(height: 16),
                    _BackupOptionTile(
                      icon: Icons.table_view_outlined,
                      color: Colors.green.shade700,
                      title: 'Business Excel Backup (.xlsx)',
                      subtitle: 'Sales, Customers, Products, Bulk Stock & Raw Materials',
                      enabled: !isExporting,
                      onTap: () => runExport(true),
                    ),
                    const SizedBox(height: 10),
                    _BackupOptionTile(
                      icon: Icons.data_object,
                      color: Colors.indigo.shade700,
                      title: 'Full System Backup (.json)',
                      subtitle: 'Complete database snapshot for disaster recovery',
                      enabled: !isExporting,
                      onTap: () => runExport(false),
                    ),
                    if (isExporting) ...[
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              statusText ?? 'Exporting...',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ] else if (statusText != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.green.shade200),
                        ),
                        child: Text(
                          statusText!,
                          style: TextStyle(color: Colors.green.shade900, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                    if (errorText != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Text(
                          errorText!,
                          style: TextStyle(color: AppColors.outOfStockAlert, fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isExporting ? null : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  static Future<Map<String, int>> _exportFullJsonBackup(BuildContext context, DatabaseService db) async {
    final res = await db.fetchFullBackup();
    if (res['success'] != true) {
      throw Exception(res['message'] ?? 'Backup export failed on server');
    }
    final prettyJson = const JsonEncoder.withIndent('  ').convert(res);
    final filename = 'captain_masala_backup_${_stamp()}.json';
    if (!context.mounted) return {};
    await FileExportHelper.shareOrDownloadText(
      context,
      content: prettyJson,
      filename: filename,
      mimeType: 'application/json',
      subject: 'Captain Masala Full Database Backup',
    );
    final rawCounts = (res['counts'] as Map?) ?? {};
    return rawCounts.map((k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0));
  }

  static Future<void> _exportExcelWorkbook(BuildContext context, DatabaseService db) async {
    // Prefer fresh server snapshot; fall back to live loaded data if needed
    Map<String, dynamic>? serverData;
    final res = await db.fetchFullBackup();
    if (res['success'] == true && res['data'] is Map) {
      serverData = Map<String, dynamic>.from(res['data'] as Map);
    }

    final excel = xl.Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();

    void writeSheet(String name, List<String> headers, List<List<dynamic>> rows) {
      final sheet = excel[name];
      sheet.appendRow(headers.map((h) => xl.TextCellValue(h)).toList());
      for (final r in rows) {
        sheet.appendRow(r.map<xl.CellValue>((v) {
          if (v is int) return xl.IntCellValue(v);
          if (v is double) return xl.DoubleCellValue(v);
          return xl.TextCellValue((v ?? '').toString());
        }).toList());
      }
    }

    // 1. Sales & Bills
    final salesRows = serverData != null
        ? ((serverData['sales'] as List?) ?? []).map((s) {
            final m = s as Map;
            return [
              m['invoiceNumber'] ?? '',
              m['dateTime'] ?? '',
              m['shopName'] ?? m['customerName'] ?? '',
              m['sellerName'] ?? '',
              (m['finalAmount'] as num?)?.toDouble() ?? 0.0,
              m['paymentMethod'] ?? 'Cash',
              m['paymentStatus'] ?? 'Paid',
              m['deliveryStatus'] ?? 'Delivered',
              m['status'] ?? 'Active',
            ];
          }).toList()
        : db.sales
            .map((s) => [
                  s.invoiceNumber,
                  DateFormat('yyyy-MM-dd HH:mm').format(s.dateTime),
                  s.shopName.isNotEmpty ? s.shopName : s.customerName,
                  s.sellerName,
                  s.finalAmount,
                  s.paymentMethod,
                  s.paymentStatus,
                  s.deliveryStatus,
                  s.status,
                ])
            .toList();
    writeSheet(
      'Sales & Bills',
      ['Invoice #', 'Date', 'Shop / Customer', 'Seller', 'Final Amount (Rs)', 'Payment Mode', 'Payment Status', 'Delivery Status', 'Order Status'],
      salesRows,
    );

    // 2. Customers
    final custRows = serverData != null
        ? ((serverData['customers'] as List?) ?? []).map((c) {
            final m = c as Map;
            return [
              m['shopName'] ?? '',
              m['ownerName'] ?? '',
              m['mobileNumber'] ?? '',
              m['address'] ?? '',
              m['city'] ?? '',
              m['district'] ?? '',
              m['handledByName'] ?? '',
            ];
          }).toList()
        : db.customers
            .map((c) => [c.shopName, c.ownerName, c.mobileNumber, c.address, c.city, c.district, c.handledByName ?? ''])
            .toList();
    writeSheet(
      'Customers',
      ['Shop Name', 'Owner Name', 'Mobile', 'Address', 'City', 'District', 'Handled By'],
      custRows,
    );

    // 3. Products & Stock
    final prodRows = serverData != null
        ? ((serverData['products'] as List?) ?? []).map((p) {
            final m = p as Map;
            return [
              m['name'] ?? '',
              m['packSize'] ?? '',
              (m['wholesalePrice'] as num?)?.toDouble() ?? 0.0,
              (m['originalPrice'] as num?)?.toDouble() ?? 0.0,
              (m['costPrice'] as num?)?.toDouble() ?? 0.0,
              (m['remainingStock'] as num?)?.toDouble() ?? 0.0,
              m['gstRate'] ?? 5.0,
              m['hsnCode'] ?? '0910',
            ];
          }).toList()
        : db.products
            .map((p) => [p.name, p.packSize, p.wholesalePrice, p.originalPrice, p.costPrice, p.remainingStock, p.gstRate, p.hsnCode])
            .toList();
    writeSheet(
      'Products & Stock',
      ['Product Name', 'Pack Size', 'Selling Price (Rs)', 'MRP (Rs)', 'Cost Price (Rs)', 'Remaining Pkts', 'GST %', 'HSN'],
      prodRows,
    );

    // 4. Master Bulk Stock
    final masterRows = serverData != null
        ? ((serverData['masterProducts'] as List?) ?? []).map((m) {
            final row = m as Map;
            return [row['name'] ?? '', (row['totalStockKg'] as num?)?.toDouble() ?? 0.0];
          }).toList()
        : db.masterProducts.map((m) => [m.name, m.totalStockKg]).toList();
    writeSheet('Master Bulk Stock', ['Master Product', 'Bulk Stock (kg)'], masterRows);

    // 5. Raw Materials
    final rawRows = serverData != null
        ? ((serverData['rawMaterials'] as List?) ?? []).map((r) {
            final m = r as Map;
            return [
              m['name'] ?? '',
              (m['currentStock'] as num?)?.toDouble() ?? 0.0,
              m['unit'] ?? 'kg',
              (m['costPerUnit'] as num?)?.toDouble() ?? (m['averageCostPerUnit'] as num?)?.toDouble() ?? 0.0,
            ];
          }).toList()
        : db.rawMaterials.map((r) => [r.name, r.currentStock, r.unit, r.costPerUnit]).toList();
    writeSheet('Raw Materials', ['Material Name', 'Current Stock', 'Unit', 'Avg Cost / Unit (Rs)'], rawRows);

    if (defaultSheet != null && defaultSheet != 'Sales & Bills') {
      excel.delete(defaultSheet);
    }

    final encoded = excel.encode();
    if (encoded == null) {
      throw Exception('Failed to generate Excel workbook.');
    }

    if (!context.mounted) return;
    await FileExportHelper.shareOrDownloadBytes(
      context,
      bytes: Uint8List.fromList(encoded),
      filename: 'captain_masala_business_backup_${_stamp()}.xlsx',
      mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      subject: 'Captain Masala Business Excel Backup',
    );
  }
}

class _BackupOptionTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool enabled;
  final VoidCallback onTap;

  const _BackupOptionTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
                ],
              ),
            ),
            Icon(Icons.download_rounded, color: color, size: 20),
          ],
        ),
      ),
    );
  }
}
