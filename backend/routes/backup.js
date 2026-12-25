const express = require('express');
const { protect, superAdmin } = require('../middleware/auth');

const Category = require('../models/Category');
const MasterProduct = require('../models/MasterProduct');
const Product = require('../models/Product');
const Customer = require('../models/Customer');
const Sale = require('../models/Sale');
const RawMaterial = require('../models/RawMaterial');
const PackagingMaterial = require('../models/PackagingMaterial');
const Recipe = require('../models/Recipe');
const ManufacturingBatch = require('../models/ManufacturingBatch');
const ProductionPlan = require('../models/ProductionPlan');
const MaterialIssue = require('../models/MaterialIssue');
const QualityControl = require('../models/QualityControl');
const FinishedGoodsBatch = require('../models/FinishedGoodsBatch');
const BatchCosting = require('../models/BatchCosting');
const PackagingAllocation = require('../models/PackagingAllocation');
const SemiFinishedGoods = require('../models/SemiFinishedGoods');
const InventoryLog = require('../models/InventoryLog');
const StockAdjustment = require('../models/StockAdjustment');
const StockAlert = require('../models/StockAlert');
const DailyStockValuation = require('../models/DailyStockValuation');
const User = require('../models/User');

const router = express.Router();

// @desc    Export full database snapshot for Super Admin backup
// @route   GET /api/backup/export
// @access  Private/SuperAdmin
router.get('/export', protect, superAdmin, async (req, res) => {
  try {
    const [
      categories,
      masterProducts,
      products,
      customers,
      sales,
      rawMaterials,
      packagingMaterials,
      recipes,
      manufacturingBatches,
      productionPlans,
      materialIssues,
      qualityControls,
      finishedGoodsBatches,
      batchCostings,
      packagingAllocations,
      semiFinishedGoods,
      inventoryLogs,
      stockAdjustments,
      stockAlerts,
      dailyStockValuations,
      users,
    ] = await Promise.all([
      Category.find({}).lean(),
      MasterProduct.find({}).lean(),
      Product.find({}).lean(),
      Customer.find({}).lean(),
      Sale.find({}).sort({ dateTime: -1 }).lean(),
      RawMaterial.find({}).lean(),
      PackagingMaterial.find({}).lean(),
      Recipe.find({}).lean(),
      ManufacturingBatch.find({}).sort({ timestamp: -1 }).lean(),
      ProductionPlan.find({}).lean(),
      MaterialIssue.find({}).lean(),
      QualityControl.find({}).lean(),
      FinishedGoodsBatch.find({}).lean(),
      BatchCosting.find({}).lean(),
      PackagingAllocation.find({}).lean(),
      SemiFinishedGoods.find({}).lean(),
      InventoryLog.find({}).sort({ timestamp: -1 }).lean(),
      StockAdjustment.find({}).lean(),
      StockAlert.find({}).lean(),
      DailyStockValuation.find({}).lean(),
      User.find({}, '-password').lean(),
    ]);

    const data = {
      categories,
      masterProducts,
      products,
      customers,
      sales,
      rawMaterials,
      packagingMaterials,
      recipes,
      manufacturingBatches,
      productionPlans,
      materialIssues,
      qualityControls,
      finishedGoodsBatches,
      batchCostings,
      packagingAllocations,
      semiFinishedGoods,
      inventoryLogs,
      stockAdjustments,
      stockAlerts,
      dailyStockValuations,
      users,
    };

    const counts = {};
    for (const [key, list] of Object.entries(data)) {
      counts[key] = Array.isArray(list) ? list.length : 0;
    }

    res.json({
      success: true,
      exportedAt: new Date().toISOString(),
      version: '1.0',
      counts,
      data,
    });
  } catch (error) {
    console.error('Backup export error:', error);
    res.status(500).json({ success: false, message: 'Failed to export backup' });
  }
});

module.exports = router;
