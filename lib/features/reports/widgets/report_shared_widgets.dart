import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/theme.dart';
import '../../../core/utils/file_export_helper.dart';
import '../../../core/widgets/responsive_layout.dart';

class ReportFormatters {
  static final NumberFormat inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  static final NumberFormat inrPrecise = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  static final DateFormat shortDate = DateFormat('dd MMM yyyy');
  static final DateFormat dateTime = DateFormat('dd MMM yyyy, hh:mm a');
  static final DateFormat apiDate = DateFormat('yyyy-MM-dd');

  static double asDouble(dynamic v) => (v is num) ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0.0;
  static int asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 0;

  static String formatDateStr(dynamic iso) {
    if (iso == null) return '-';
    final dt = DateTime.tryParse(iso.toString());
    if (dt == null) return iso.toString();
    return dateTime.format(dt.toLocal());
  }

  static String formatDayKey(String key) {
    final dt = DateTime.tryParse(key);
    if (dt == null) return key;
    return DateFormat('EEE, dd MMM yyyy').format(dt);
  }
}

class ReportDateFilterBar extends StatelessWidget {
  final String selectedPreset;
  final DateTime? startDate;
  final DateTime? endDate;
  final ValueChanged<String> onPresetChanged;
  final VoidCallback onPickCustomRange;
  final TextEditingController? searchController;
  final String? searchHint;
  final ValueChanged<String>? onSearchChanged;
  final Widget? extraFilter;
  final bool includeAllTime;

  const ReportDateFilterBar({
    super.key,
    required this.selectedPreset,
    required this.startDate,
    required this.endDate,
    required this.onPresetChanged,
    required this.onPickCustomRange,
    this.searchController,
    this.searchHint,
    this.onSearchChanged,
    this.extraFilter,
    this.includeAllTime = true,
  });

  @override
  Widget build(BuildContext context) {
    final presets = <String>[
      'Today',
      'Yesterday',
      'This Week',
      'This Month',
      if (includeAllTime) 'All Time',
      'Custom',
    ];

    String rangeLabel = 'All Dates';
    if (startDate != null && endDate != null) {
      final s = ReportFormatters.shortDate.format(startDate!);
      final e = ReportFormatters.shortDate.format(endDate!);
      rangeLabel = s == e ? s : '$s - $e';
    }

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: presets.map((p) {
                final isSelected = selectedPreset == p;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(p, style: const TextStyle(fontSize: 12)),
                    selected: isSelected,
                    selectedColor: AppColors.primaryRed,
                    backgroundColor: Colors.grey.shade100,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : Colors.black87,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    ),
                    visualDensity: VisualDensity.compact,
                    onSelected: (sel) {
                      if (!sel) return;
                      if (p == 'Custom') {
                        onPickCustomRange();
                      } else {
                        onPresetChanged(p);
                      }
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onPickCustomRange,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.date_range, size: 16, color: Colors.grey.shade700),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            rangeLabel,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (extraFilter != null) ...[
                const SizedBox(width: 8),
                extraFilter!,
              ],
            ],
          ),
          if (searchController != null) ...[
            const SizedBox(height: 8),
            TextField(
              controller: searchController,
              onChanged: onSearchChanged,
              decoration: InputDecoration(
                hintText: searchHint ?? 'Search...',
                prefixIcon: const Icon(Icons.search, size: 18),
                isDense: true,
                filled: true,
                fillColor: Colors.grey.shade50,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ReportKpiCard extends StatelessWidget {
  final String label;
  final String value;
  final String? subtext;
  final IconData icon;
  final Color color;

  const ReportKpiCard({
    super.key,
    required this.label,
    required this.value,
    this.subtext,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (subtext != null && subtext!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtext!,
              style: TextStyle(fontSize: 10, color: Colors.grey.shade700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

class ReportStateView extends StatelessWidget {
  final bool isLoading;
  final String? error;
  final bool isEmpty;
  final String emptyMessage;
  final VoidCallback onRetry;
  final Widget child;

  const ReportStateView({
    super.key,
    required this.isLoading,
    required this.error,
    required this.isEmpty,
    required this.emptyMessage,
    required this.onRetry,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 48, color: Colors.red.shade400),
              const SizedBox(height: 12),
              Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.analytics_outlined, size: 52, color: Colors.grey.shade400),
              const SizedBox(height: 10),
              Text(
                emptyMessage,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }
    return ResponsiveContainer(maxWidth: 1150, child: child);
  }
}

class ReportBadge extends StatelessWidget {
  final String text;
  final Color color;

  const ReportBadge({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }
}

class ReportRankBadge extends StatelessWidget {
  final int rank;

  const ReportRankBadge({super.key, required this.rank});

  @override
  Widget build(BuildContext context) {
    if (rank <= 3) {
      final Color bg = rank == 1
          ? const Color(0xFFFFB300)
          : (rank == 2 ? const Color(0xFF90A4AE) : const Color(0xFFCD7F32));
      return Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: bg.withValues(alpha: 0.18),
          shape: BoxShape.circle,
          border: Border.all(color: bg, width: 1.5),
        ),
        child: Icon(Icons.emoji_events, size: 18, color: bg),
      );
    }
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.grey.shade300),
      ),
      alignment: Alignment.center,
      child: Text(
        '$rank',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey.shade800),
      ),
    );
  }
}

class ReportHeroSummaryCard extends StatelessWidget {
  final String title;
  final String primaryValue;
  final String? subtitle;
  final List<MapEntry<String, String>> metrics;
  final List<Color>? gradientColors;

  const ReportHeroSummaryCard({
    super.key,
    required this.title,
    required this.primaryValue,
    this.subtitle,
    this.metrics = const [],
    this.gradientColors,
  });

  @override
  Widget build(BuildContext context) {
    final colors = gradientColors ?? [const Color(0xFF1C2434), const Color(0xFF2B364B)];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.28),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title.toUpperCase(),
                style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.8),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            primaryValue,
            style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
          ),
          if (metrics.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: metrics.map((m) {
                  return Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.key,
                          style: const TextStyle(color: Colors.white70, fontSize: 10),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          m.value,
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ReportGrandTotalBar extends StatelessWidget {
  final String label;
  final String rightLabel;
  final String? subtext;
  final Color accentColor;

  const ReportGrandTotalBar({
    super.key,
    required this.label,
    required this.rightLabel,
    this.subtext,
    this.accentColor = AppColors.primaryRed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accentColor)),
                if (subtext != null)
                  Text(subtext!, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
              ],
            ),
          ),
          Text(
            rightLabel,
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: accentColor),
          ),
        ],
      ),
    );
  }
}

class ReportExportHelper {
  static pw.ThemeData? _cachedPdfTheme;

  /// Loads Unicode-capable Roboto fonts so symbols like ₹ render cleanly in PDFs.
  static Future<pw.ThemeData> loadPdfTheme() async {
    if (_cachedPdfTheme != null) return _cachedPdfTheme!;
    final regularData = await rootBundle.load('assets/fonts/roboto-regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/roboto-bold.ttf');
    final regularFont = pw.Font.ttf(regularData);
    final boldFont = pw.Font.ttf(boldData);
    _cachedPdfTheme = pw.ThemeData.withFont(
      base: regularFont,
      bold: boldFont,
    );
    return _cachedPdfTheme!;
  }

  static String _escapeCsv(dynamic val) {
    final s = (val ?? '').toString().replaceAll('"', '""');
    return '"$s"';
  }

  static Future<void> exportCsv(
    BuildContext context, {
    required String filename,
    required String subject,
    required List<String> headers,
    required List<List<dynamic>> rows,
  }) async {
    try {
      final buffer = StringBuffer();
      buffer.writeln(headers.map(_escapeCsv).join(','));
      for (final row in rows) {
        buffer.writeln(row.map(_escapeCsv).join(','));
      }
      await FileExportHelper.shareOrDownloadText(
        context,
        content: buffer.toString(),
        filename: filename,
        mimeType: 'text/csv',
        subject: subject,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('CSV export failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  static Future<void> exportPdf(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<MapEntry<String, String>> summaryItems,
    required List<String> headers,
    required List<List<String>> rows,
    required String filename,
  }) async {
    try {
      final pdfTheme = await loadPdfTheme();
      final pdf = pw.Document(theme: pdfTheme);
      final primaryRed = PdfColor.fromHex('#C8102E');
      final isWide = headers.length >= 7;

      pdf.addPage(
        pw.MultiPage(
          pageFormat: isWide ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(24),
          header: (ctx) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('CAPTAIN MASALA', style: pw.TextStyle(color: primaryRed, fontSize: 18, fontWeight: pw.FontWeight.bold)),
                      pw.Text(title.toUpperCase(), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(subtitle, style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                      pw.Text('Generated: ${DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now())}',
                          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 6),
              pw.Divider(color: primaryRed, thickness: 1.5),
            ],
          ),
          build: (ctx) => [
            if (summaryItems.isNotEmpty) ...[
              pw.Wrap(
                spacing: 8,
                runSpacing: 8,
                children: summaryItems.map((e) {
                  return pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.grey100,
                      borderRadius: pw.BorderRadius.circular(6),
                      border: pw.Border.all(color: PdfColors.grey300),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(e.key, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
                        pw.Text(e.value, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                  );
                }).toList(),
              ),
              pw.SizedBox(height: 14),
            ],
            if (rows.isEmpty)
              pw.Text('No records available for the selected filters.')
            else
              pw.TableHelper.fromTextArray(
                headers: headers,
                data: rows,
                tableWidth: pw.TableWidth.max,
                headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: isWide ? 7.5 : 8),
                headerDecoration: pw.BoxDecoration(color: primaryRed),
                cellStyle: pw.TextStyle(fontSize: isWide ? 7.5 : 8),
                cellPadding: pw.EdgeInsets.symmetric(horizontal: isWide ? 4 : 5, vertical: 4),
                oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey50),
              ),
          ],
        ),
      );

      final pdfBytes = Uint8List.fromList(await pdf.save());
      if (!context.mounted) return;
      await FileExportHelper.shareOrDownloadBytes(
        context,
        bytes: pdfBytes,
        filename: filename,
        mimeType: 'application/pdf',
        subject: 'Captain Masala - $title',
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF export failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }
}

/// Shared date range state helper for report screens
mixin ReportDateMixin<T extends StatefulWidget> on State<T> {
  String selectedPreset = 'This Month';
  DateTime? startDate;
  DateTime? endDate;

  void initDatePreset(String preset) {
    selectedPreset = preset;
    applyDatePreset(preset, triggerLoad: false);
  }

  void applyDatePreset(String preset, {bool triggerLoad = true}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    selectedPreset = preset;

    switch (preset) {
      case 'Today':
        startDate = today;
        endDate = today;
        break;
      case 'Yesterday':
        final yest = today.subtract(const Duration(days: 1));
        startDate = yest;
        endDate = yest;
        break;
      case 'This Week':
        startDate = today.subtract(Duration(days: today.weekday - 1));
        endDate = today;
        break;
      case 'This Month':
        startDate = DateTime(today.year, today.month, 1);
        endDate = today;
        break;
      case 'All Time':
      default:
        startDate = null;
        endDate = null;
        break;
    }
    if (triggerLoad && mounted) {
      setState(() {});
      loadReport();
    }
  }

  Future<void> pickCustomDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDateRange: (startDate != null && endDate != null)
          ? DateTimeRange(start: startDate!, end: endDate!)
          : DateTimeRange(
              start: DateTime.now().subtract(const Duration(days: 7)),
              end: DateTime.now(),
            ),
    );
    if (picked != null && mounted) {
      setState(() {
        selectedPreset = 'Custom';
        startDate = picked.start;
        endDate = picked.end;
      });
      loadReport();
    }
  }

  String get currentDateRangeLabel {
    if (startDate == null || endDate == null) return 'All Time';
    final s = ReportFormatters.shortDate.format(startDate!);
    final e = ReportFormatters.shortDate.format(endDate!);
    return s == e ? s : '$s - $e';
  }

  Future<void> loadReport();
}
