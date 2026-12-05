import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:flutter/material.dart' show debugPrint;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../core/models/manufacturing_batch.dart';
import '../../core/utils/file_export_helper.dart';
import 'widgets/report_shared_widgets.dart';

class BatchReportPdfGenerator {
  static Future<void> generateAndSharePdf(
    ManufacturingBatch batch, {
    List<dynamic> allocations = const [],
    bool includeRawMaterials = true,
  }) async {
    final pdfTheme = await ReportExportHelper.loadPdfTheme();
    final pdf = pw.Document(theme: pdfTheme);

    // Theme colors
    final primaryOrange = PdfColor.fromHex('#E65100');
    final tableHeaderDark = PdfColor.fromHex('#1A233A');
    final tagYellow = PdfColor.fromHex('#FFF59D');
    final dividerColor = PdfColor.fromHex('#EEEEEE');
    
    final dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
    final currencyFormat = NumberFormat.currency(symbol: '', decimalDigits: 2);

    pdf.addPage(
      pw.MultiPage(
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return [
            // Header Row
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'CAPTAIN MASALA AND SPICES',
                      style: pw.TextStyle(
                        color: primaryOrange,
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 8),
                    pw.Text('GSTIN: 33AAVFC7408B1ZK', style: const pw.TextStyle(color: PdfColors.grey600, fontSize: 10)),
                    pw.SizedBox(height: 2),
                    pw.Text('3/238-B , PUTHUR ITTERI ROAD, NETHIMEDU, SALEM-636002, TAMILNADU', style: const pw.TextStyle(color: PdfColors.grey600, fontSize: 10)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'MANUFACTURING REPORT',
                      style: pw.TextStyle(
                        color: tableHeaderDark,
                        fontSize: 14,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text('Batch ID: ${batch.id != null ? batch.id!.substring(0, 8).toUpperCase() : 'N/A'}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                    pw.SizedBox(height: 2),
                    pw.Text('Date: ${batch.timestamp != null ? dateFormat.format(batch.timestamp!) : 'N/A'}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                    pw.SizedBox(height: 2),
                    pw.Text('Created by: ${batch.createdByName ?? 'N/A'}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                    pw.SizedBox(height: 6),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: pw.BoxDecoration(
                        color: tagYellow,
                        borderRadius: pw.BorderRadius.circular(12),
                      ),
                      child: pw.Text(
                        batch.status ?? 'COMPLETED',
                        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.brown900),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            
            pw.SizedBox(height: 16),
            pw.Divider(color: primaryOrange, thickness: 2),
            pw.SizedBox(height: 16),

            // Product and Batch Overview / Raw Material Info
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: dividerColor),
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('TARGET PRODUCT', style: pw.TextStyle(fontSize: 9, color: primaryOrange, fontWeight: pw.FontWeight.bold)),
                        pw.SizedBox(height: 4),
                        pw.Text(batch.targetProductName ?? 'Unknown', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: tableHeaderDark)),
                      ],
                    ),
                  ),
                ),
                pw.SizedBox(width: 16),
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: dividerColor),
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          includeRawMaterials ? 'RAW MATERIAL SUMMARY' : 'PRODUCTION SUMMARY',
                          style: pw.TextStyle(fontSize: 9, color: primaryOrange, fontWeight: pw.FontWeight.bold),
                        ),
                        pw.SizedBox(height: 4),
                        if (includeRawMaterials)
                          pw.Text(
                            'Total Cost: Rs. ${currencyFormat.format(batch.rawMaterials.isNotEmpty ? batch.rawMaterials.fold(0.0, (sum, item) => sum + (item.amount ?? 0)) : (batch.rawMaterialAmount ?? 0))}',
                            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: tableHeaderDark),
                          )
                        else
                          pw.Text(
                            'Final Yield: ${batch.finalOutputWeight} kg (${batch.yieldPercentage.toStringAsFixed(1)}%)',
                            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: tableHeaderDark),
                          ),
                      ],
                    ),
                  ),
                ),
              ]
            ),

            if (includeRawMaterials && (batch.rawMaterials.isNotEmpty || batch.rawMaterialName != null)) ...[
              pw.SizedBox(height: 20),
              pw.Text('RAW MATERIALS & INGREDIENTS', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: tableHeaderDark)),
              pw.SizedBox(height: 8),
              pw.Table(
                border: null,
                columnWidths: {
                  0: const pw.FixedColumnWidth(30),   // #
                  1: const pw.FlexColumnWidth(4),     // MATERIAL NAME
                  2: const pw.FlexColumnWidth(2),     // QTY (KG)
                  3: const pw.FlexColumnWidth(2),     // AMOUNT
                  4: const pw.FlexColumnWidth(2),     // GST
                  5: const pw.FlexColumnWidth(2.5),   // TOTAL (RS.)
                },
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: tableHeaderDark,
                      borderRadius: const pw.BorderRadius.vertical(top: pw.Radius.circular(6)),
                    ),
                    children: [
                      _buildHeaderCell('#'),
                      _buildHeaderCell('RAW MATERIAL'),
                      _buildHeaderCell('QTY (kg)', alignRight: true),
                      _buildHeaderCell('AMOUNT (Rs.)', alignRight: true),
                      _buildHeaderCell('GST', alignRight: true),
                      _buildHeaderCell('TOTAL (Rs.)', alignRight: true),
                    ],
                  ),
                  if (batch.rawMaterials.isNotEmpty)
                    ...batch.rawMaterials.asMap().entries.map((entry) {
                      final idx = entry.key + 1;
                      final item = entry.value;
                      return pw.TableRow(
                        decoration: const pw.BoxDecoration(
                          border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey200)),
                        ),
                        children: [
                          _buildDataCell('$idx'),
                          _buildDataCell(item.name),
                          _buildDataCell(item.quantity.toStringAsFixed(2), alignRight: true),
                          _buildDataCell(item.amount != null ? currencyFormat.format(item.amount!) : '-', alignRight: true),
                          _buildDataCell(item.gstPercentage != null ? '${item.gstPercentage}%' : '0%', alignRight: true),
                          _buildDataCell(item.amount != null ? currencyFormat.format(item.totalCost) : '-', alignRight: true),
                        ],
                      );
                    }).toList()
                  else
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(
                        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey200)),
                      ),
                      children: [
                        _buildDataCell('1'),
                        _buildDataCell(batch.rawMaterialName ?? 'Raw Material'),
                        _buildDataCell(batch.rawMaterialQuantity?.toStringAsFixed(2) ?? '0.00', alignRight: true),
                        _buildDataCell(batch.rawMaterialAmount != null ? currencyFormat.format(batch.rawMaterialAmount!) : '-', alignRight: true),
                        _buildDataCell(batch.gstPercentage != null ? '${batch.gstPercentage}%' : '0%', alignRight: true),
                        _buildDataCell(currencyFormat.format((batch.rawMaterialAmount ?? 0) + batch.totalGstAmount), alignRight: true),
                      ],
                    ),
                ],
              ),
            ],

            pw.SizedBox(height: 24),

            // Processing Table
            pw.Table(
              border: null,
              columnWidths: {
                0: const pw.FixedColumnWidth(30),   // #
                1: const pw.FlexColumnWidth(3),     // STAGE
                2: const pw.FlexColumnWidth(2),     // BEFORE
                3: const pw.FlexColumnWidth(2),     // AFTER
                4: const pw.FlexColumnWidth(2),     // LOSS
              },
              children: [
                pw.TableRow(
                  decoration: pw.BoxDecoration(
                    color: tableHeaderDark,
                    borderRadius: const pw.BorderRadius.vertical(top: pw.Radius.circular(6)),
                  ),
                  children: [
                    _buildHeaderCell('#'),
                    _buildHeaderCell('PROCESS STAGE'),
                    _buildHeaderCell('BEFORE (kg)', alignRight: true),
                    _buildHeaderCell('AFTER (kg)', alignRight: true),
                    _buildHeaderCell('LOSS (kg)', alignRight: true),
                  ],
                ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey200)),
                  ),
                  children: [
                    _buildDataCell('1'),
                    _buildDataCell('Drying'),
                    _buildDataCell(batch.weightBeforeDrying?.toStringAsFixed(2) ?? '-', alignRight: true),
                    _buildDataCell(batch.weightAfterDrying?.toStringAsFixed(2) ?? '-', alignRight: true),
                    _buildDataCell(batch.dryingLoss.toStringAsFixed(2), alignRight: true),
                  ],
                ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey200)),
                  ),
                  children: [
                    _buildDataCell('2'),
                    _buildDataCell('Grinding'),
                    _buildDataCell(batch.weightBeforeGrinding?.toStringAsFixed(2) ?? '-', alignRight: true),
                    _buildDataCell(batch.weightAfterGrinding?.toStringAsFixed(2) ?? '-', alignRight: true),
                    _buildDataCell(batch.grindingLoss.toStringAsFixed(2), alignRight: true),
                  ],
                ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey200)),
                  ),
                  children: [
                    _buildDataCell(''),
                    _buildDataCell('TOTAL LOSS', isTotal: true),
                    _buildDataCell(''),
                    _buildDataCell(''),
                    _buildDataCell(batch.totalLoss.toStringAsFixed(2), alignRight: true, isTotal: true, color: PdfColors.red800),
                  ],
                ),
              ],
            ),

            if (allocations.isNotEmpty) ...[
              pw.SizedBox(height: 24),
              pw.Text('PACKAGING & STOCK ALLOCATIONS', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: tableHeaderDark)),
              pw.SizedBox(height: 8),
              ...allocations.map((alloc) {
                final items = alloc['allocations'] as List;
                return pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 12),
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: dividerColor),
                    borderRadius: pw.BorderRadius.circular(6),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('ID: ${alloc['allocationNumber'] ?? ''}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                          pw.Text('Status: ${alloc['status']}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10, color: primaryOrange)),
                        ]
                      ),
                      pw.Divider(color: dividerColor),
                      ...items.map((item) {
                        final product = item['productId'];
                        final pName = product != null ? product['name'] : 'Unknown Product';
                        final packSize = product != null ? product['packSize'] : 'N/A';
                        final packets = item['calculatedPacketCount'] ?? 0;
                        return pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 2),
                          child: pw.Row(
                            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text('$pName ($packSize)', style: const pw.TextStyle(fontSize: 10)),
                              pw.Text('$packets pkts', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                            ]
                          )
                        );
                      }).toList(),
                      pw.Divider(color: dividerColor),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('Total Weight', style: const pw.TextStyle(fontSize: 10)),
                          pw.Text('${alloc['totalAllocatedKg']} kg', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        ]
                      )
                    ]
                  )
                );
              }).toList(),
            ],

            pw.SizedBox(height: 24),

              // Summary Boxes
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  // Final Yield
                  pw.Container(
                    width: includeRawMaterials ? 200 : 250,
                    padding: const pw.EdgeInsets.all(16),
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('#E8F5E9'), // Light Green
                      border: pw.Border.all(color: PdfColor.fromHex('#81C784')),
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('FINAL YIELD', style: pw.TextStyle(fontSize: 10, color: PdfColor.fromHex('#2E7D32'), fontWeight: pw.FontWeight.bold)),
                        pw.SizedBox(height: 4),
                        pw.Text('${batch.finalOutputWeight} kg', style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#1B5E20'))),
                        pw.SizedBox(height: 8),
                        pw.Text('Yield Percentage: ${batch.yieldPercentage.toStringAsFixed(2)}%', style: const pw.TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),

                  // Cost Box (Only included if raw materials and costs are requested)
                  if (includeRawMaterials)
                    pw.Container(
                      width: 250,
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: tableHeaderDark),
                        borderRadius: pw.BorderRadius.circular(6),
                      ),
                      child: pw.Column(
                        children: [
                          pw.Container(
                            width: double.infinity,
                            padding: const pw.EdgeInsets.all(8),
                            decoration: pw.BoxDecoration(
                              color: tableHeaderDark,
                              borderRadius: const pw.BorderRadius.vertical(top: pw.Radius.circular(5)),
                            ),
                            child: pw.Text('COST SUMMARY', style: pw.TextStyle(color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold)),
                          ),
                          
                          _buildSummaryRow(
                            'Raw Material Amount', 
                            currencyFormat.format(batch.rawMaterials.isNotEmpty 
                              ? batch.rawMaterials.fold(0.0, (sum, item) => sum + (item.amount ?? 0))
                              : (batch.rawMaterialAmount ?? 0))
                          ),
                          pw.Divider(height: 0, color: dividerColor),
                          _buildSummaryRow(
                            batch.rawMaterials.isNotEmpty 
                              ? 'Total GST' 
                              : 'GST (${batch.gstPercentage}%)', 
                            currencyFormat.format(batch.totalGstAmount)
                          ),
                          if (batch.dryingCost > 0) ...[
                            pw.Divider(height: 0, color: dividerColor),
                            _buildSummaryRow('Drying Process Cost', currencyFormat.format(batch.dryingCost)),
                          ],
                          if (batch.grindingCost > 0) ...[
                            pw.Divider(height: 0, color: dividerColor),
                            _buildSummaryRow('Grinding Process Cost', currencyFormat.format(batch.grindingCost)),
                          ],
                          if (batch.otherCosts.isNotEmpty)
                            ...batch.otherCosts.map((cost) {
                              final cName = cost['name']?.toString() ?? 'Other Cost';
                              final cAmt = (cost['amount'] as num?)?.toDouble() ?? 0.0;
                              return pw.Column(
                                children: [
                                  pw.Divider(height: 0, color: dividerColor),
                                  _buildSummaryRow(cName, currencyFormat.format(cAmt)),
                                ],
                              );
                            }),
                          
                          pw.Container(
                            width: double.infinity,
                            padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: pw.BoxDecoration(
                              color: tableHeaderDark,
                              borderRadius: const pw.BorderRadius.vertical(bottom: pw.Radius.circular(5)),
                            ),
                            child: pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('TOTAL COST', style: pw.TextStyle(color: PdfColors.white, fontSize: 11, fontWeight: pw.FontWeight.bold)),
                                pw.Text('Rs. ${currencyFormat.format(batch.totalCost)}', 
                                  style: pw.TextStyle(color: PdfColor.fromHex('#EF5350'), fontSize: 14, fontWeight: pw.FontWeight.bold)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),

              pw.Spacer(),

              // Footer
              pw.Center(
                child: pw.Column(
                  children: [
                    pw.Text('This is a computer-generated document. No signature required.', style: const pw.TextStyle(color: PdfColors.grey500, fontSize: 9)),
                    pw.SizedBox(height: 2),
                    pw.Text('Generated on ${DateFormat('M/d/yyyy').format(DateTime.now())}', style: const pw.TextStyle(color: PdfColors.grey500, fontSize: 8)),
                  ],
                ),
              ),
            ];
        },
      ),
    );

    try {
      final bytes = Uint8List.fromList(await pdf.save());
      await FileExportHelper.shareOrDownloadBytes(
        null,
        bytes: bytes,
        filename: 'manufacturing_report_${DateTime.now().millisecondsSinceEpoch}.pdf',
        mimeType: 'application/pdf',
        subject: 'Manufacturing Batch Report - ${batch.targetProductName}',
      );
    } catch (e) {
      debugPrint('Error generating PDF: $e');
    }
  }

  static pw.Widget _buildHeaderCell(String text, {bool alignRight = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      child: pw.Text(
        text,
        textAlign: alignRight ? pw.TextAlign.right : pw.TextAlign.left,
        style: pw.TextStyle(color: PdfColors.white, fontSize: 8, fontWeight: pw.FontWeight.bold),
      ),
    );
  }

  static pw.Widget _buildDataCell(String text, {bool alignRight = false, bool isTotal = false, PdfColor? color}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      child: pw.Text(
        text,
        textAlign: alignRight ? pw.TextAlign.right : pw.TextAlign.left,
        style: pw.TextStyle(
          color: color ?? (isTotal ? PdfColor.fromHex('#00796B') : PdfColors.black),
          fontSize: 9,
          fontWeight: isTotal ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  static pw.Widget _buildSummaryRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: const pw.TextStyle(color: PdfColors.grey700, fontSize: 10)),
          pw.Text('Rs. $value', style: pw.TextStyle(color: PdfColors.black, fontSize: 10, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );
  }
}
