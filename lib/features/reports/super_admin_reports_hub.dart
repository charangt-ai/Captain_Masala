import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/permissions.dart';
import '../../core/services/backup_export_service.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/services/database_service.dart';
import '../../core/theme.dart';
import 'reports_part1_screens.dart';
import 'reports_part2_screens.dart';

class ReportCatalogItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final WidgetBuilder builder;

  const ReportCatalogItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.builder,
  });
}

class SuperAdminReportsHub extends StatelessWidget {
  final bool isEmbedded;

  const SuperAdminReportsHub({super.key, this.isEmbedded = false});

  static List<ReportCatalogItem> get allReports => [
        ReportCatalogItem(
          title: 'Day-End Report',
          subtitle: 'EOD cash, UPI & credit closing',
          icon: Icons.summarize_outlined,
          color: Colors.green.shade800,
          builder: (_) => const DayEndReportScreen(),
        ),
        ReportCatalogItem(
          title: 'Datewise Sales',
          subtitle: 'Daily revenue trends & chart',
          icon: Icons.calendar_month_outlined,
          color: Colors.indigo.shade700,
          builder: (_) => const DatewiseSalesReportScreen(),
        ),
        ReportCatalogItem(
          title: 'Bill Wise Sales',
          subtitle: 'Complete invoice register',
          icon: Icons.receipt_long_outlined,
          color: AppColors.primaryRed,
          builder: (_) => const BillWiseSalesReportScreen(),
        ),
        ReportCatalogItem(
          title: 'Customerwise Sales',
          subtitle: 'Shop spend & credit dues',
          icon: Icons.storefront_outlined,
          color: Colors.teal.shade700,
          builder: (_) => const CustomerWiseSalesReportScreen(),
        ),
        ReportCatalogItem(
          title: 'Productwise Sales',
          subtitle: 'SKU velocity & kg sold',
          icon: Icons.inventory_2_outlined,
          color: Colors.deepPurple.shade700,
          builder: (_) => const ProductWiseSalesReportScreen(),
        ),
        ReportCatalogItem(
          title: 'Categorywise Sales',
          subtitle: 'Category share & breakdown',
          icon: Icons.local_offer_outlined,
          color: Colors.orange.shade800,
          builder: (_) => const CategoryWiseSalesReportScreen(),
        ),
        ReportCatalogItem(
          title: 'Employeewise Sales',
          subtitle: 'Seller & rep leaderboard',
          icon: Icons.badge_outlined,
          color: Colors.blue.shade800,
          builder: (_) => const EmployeeWiseSalesReportScreen(),
        ),
        ReportCatalogItem(
          title: 'Sales Order Report',
          subtitle: 'Delivery & order pipeline',
          icon: Icons.local_shipping_outlined,
          color: Colors.brown.shade700,
          builder: (_) => const SalesOrderReportScreen(),
        ),
        ReportCatalogItem(
          title: 'Profit Report',
          subtitle: 'COGS, margins & net profit',
          icon: Icons.trending_up,
          color: Colors.green.shade900,
          builder: (_) => const ProfitReportScreen(),
        ),
        ReportCatalogItem(
          title: 'GST Report',
          subtitle: 'HSN, CGST/SGST & GSTR export',
          icon: Icons.request_quote_outlined,
          color: Colors.blueGrey.shade800,
          builder: (_) => const GstReportScreen(),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final db = Provider.of<DatabaseService>(context);
    final isSuperAdmin = Permissions.isSuperAdmin(db.currentUserProfile?.role);

    if (!isSuperAdmin) {
      return Scaffold(
        appBar: isEmbedded ? null : AppBar(title: const Text('Super Admin Reports')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_outline, size: 56, color: Colors.red),
                SizedBox(height: 12),
                Text(
                  'Super Admin Access Only',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 6),
                Text(
                  'Executive Sales, Profit, and GST reports require a Super Admin login.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final isDesktop = ResponsiveLayout.isDesktop(context);
    final grid = GridView.builder(
      shrinkWrap: isEmbedded,
      physics: isEmbedded ? const NeverScrollableScrollPhysics() : null,
      padding: isEmbedded ? EdgeInsets.zero : EdgeInsets.all(isDesktop ? 20 : 16),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: ResponsiveLayout.gridCount(context, mobile: 2, tablet: 3, desktop: 4, wide: 5),
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: isDesktop ? 1.35 : 1.25,
      ),
      itemCount: allReports.length,
      itemBuilder: (ctx, idx) {
        final item = allReports[idx];
        return InkWell(
          onTap: () {
            Navigator.push(context, MaterialPageRoute(builder: item.builder));
          },
          borderRadius: BorderRadius.circular(14),
          child: Card(
            elevation: 1.5,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: item.color.withValues(alpha: 0.2)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: item.color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(item.icon, size: 22, color: item.color),
                      ),
                      Icon(Icons.arrow_forward_ios, size: 13, color: Colors.grey.shade400),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (isEmbedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.analytics, color: Colors.green.shade800, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Super Admin Sales Reports',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: AppColors.textDark),
                ),
              ),
              TextButton.icon(
                onPressed: () => BackupExportService.showBackupDialog(context),
                icon: Icon(Icons.cloud_download_outlined, size: 16, color: Colors.indigo.shade700),
                label: Text('Backup', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.indigo.shade700)),
                style: TextButton.styleFrom(
                  backgroundColor: Colors.indigo.shade50,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.green.shade300),
                ),
                child: Text(
                  '10 Reports',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.green.shade800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Executive daily closing, invoice audit, velocity, profit & GSTR analytics',
            style: TextStyle(color: AppColors.textLight, fontSize: 12),
          ),
          const SizedBox(height: 12),
          grid,
        ],
      );
    }

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Super Admin Sales Reports'),
        backgroundColor: Colors.green.shade800,
        foregroundColor: Colors.white,
      ),
      body: grid,
    );
  }
}
