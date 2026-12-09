import 'package:flutter/material.dart';
import '../../core/widgets/responsive_layout.dart';
import 'raw_material_stock_screen.dart';
import '../production/quality_control_screen.dart';
import '../production/finished_goods_screen.dart';
import '../admin/manufacturing_process_screen.dart';

class InventoryDashboardScreen extends StatelessWidget {
  const InventoryDashboardScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveLayout.isDesktop(context);
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Manufacturing & Inventory Hub'),
        backgroundColor: Colors.red[800],
      ),
      body: ResponsiveContainer(
        maxWidth: 1000,
        child: ListView(
          padding: EdgeInsets.symmetric(horizontal: isDesktop ? 24 : 16, vertical: 20),
        children: [
          // STAGE 1: RAW MATERIALS PROCUREMENT
          _buildStageHeader(
            '1. Raw Materials Inventory',
            'Warehouse inventory stock, valuation & material entries',
            Icons.inventory_outlined,
            Colors.teal,
          ),
          _buildWideCard(
            context,
            title: 'Raw Material Stock',
            subtitle: 'Warehouse inventory, live valuation & add new raw materials',
            icon: Icons.category,
            accentColor: Colors.orange.shade800,
            onTap: () {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RawMaterialStockScreen()));
            },
          ),

          const SizedBox(height: 24),

          // STAGE 2: FACTORY SHOP FLOOR & PROCESSING
          _buildStageHeader(
            '2. Factory Production Floor',
            'Select product to manufacture, enter raw materials & logs',
            Icons.precision_manufacturing_outlined,
            Colors.purple,
          ),
          _buildWideCard(
            context,
            title: 'Manufacturing Process',
            subtitle: 'Select product, enter raw materials, roasting, grinding & yield',
            icon: Icons.factory,
            accentColor: Colors.purple.shade700,
            onTap: () {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ManufacturingProcessScreen()));
            },
          ),

          const SizedBox(height: 24),

          // STAGE 3: QUALITY CONTROL & BULK PACKAGING
          _buildStageHeader(
            '3. Quality, Bulk & Packaging',
            'Laboratory checks, bulk storage & packaging allocation',
            Icons.verified_outlined,
            Colors.indigo,
          ),
          GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: isDesktop ? 2.6 : 1.15,
            children: [
              _buildModernCard(
                context,
                title: 'Quality Control',
                subtitle: 'QC lab approvals',
                icon: Icons.verified,
                accentColor: Colors.amber.shade900,
                onTap: () {
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QualityControlScreen()));
                },
              ),
              _buildModernCard(
                context,
                title: 'Finished Goods',
                subtitle: 'Bulk powder batches',
                icon: Icons.inventory_2,
                accentColor: Colors.indigo.shade700,
                onTap: () {
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FinishedGoodsScreen()));
                },
              ),
            ],
          ),

          const SizedBox(height: 32),
        ],
      ),
      ),
    );
  }

  Widget _buildStageHeader(String title, String subtitle, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModernCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Card(
        elevation: 1.5,
        shadowColor: Colors.black12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.grey.shade200),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 26, color: accentColor),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWideCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: accentColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 30, color: accentColor),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey.shade400),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
