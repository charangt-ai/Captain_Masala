const express = require('express');
const router = express.Router();
const mongoose = require('mongoose');
const { protect, admin, superAdmin } = require('../middleware/auth');
const FinishedGoodsBatch = require('../models/FinishedGoodsBatch');
const MasterProduct = require('../models/MasterProduct');
const ProductionPlan = require('../models/ProductionPlan');
const InventoryLog = require('../models/InventoryLog');
const Product = require('../models/Product');

// @desc    Generate Finished Goods Batch from a passed QC
// @route   POST /api/finished-goods
// @access  Private
router.post('/', protect, superAdmin, async (req, res) => {
  const session = await mongoose.startSession();
  session.startTransaction();

  try {
    const { productionPlanId, qcId, manufacturingBatchId, initialQuantity, manufacturingDate, expiryDate } = req.body;

    let plan = null;
    if (productionPlanId && mongoose.Types.ObjectId.isValid(productionPlanId)) {
      plan = await ProductionPlan.findById(productionPlanId).session(session);
    }

    let batch = null;
    if (manufacturingBatchId && mongoose.Types.ObjectId.isValid(manufacturingBatchId)) {
      batch = await ManufacturingBatch.findById(manufacturingBatchId).session(session);
    }
    if (!batch && plan && plan._id) {
      batch = await ManufacturingBatch.findOne({ productionPlanId: plan._id }).session(session);
    }

    const masterProductId = batch ? batch.targetProductId : (plan ? plan.masterProductId : null);
    const masterProductName = batch ? batch.targetProductName : (plan ? plan.masterProductName : 'Product');

    if (!masterProductId) {
      throw new Error('Target master product not found for this batch.');
    }

    const masterProduct = await MasterProduct.findById(masterProductId).session(session);
    if (!masterProduct) throw new Error('Master product not found');

    const year = new Date().getFullYear();
    const fgPrefix = `FG-CM-${year}-`;
    const allYearFg = await FinishedGoodsBatch.find(
      { batchNumber: new RegExp(`^${fgPrefix}`) },
      { batchNumber: 1 }
    ).session(session);

    let maxFgSeq = 0;
    for (const b of allYearFg) {
      if (b.batchNumber) {
        const parts = b.batchNumber.split('-');
        const seq = parseInt(parts[parts.length - 1], 10);
        if (!isNaN(seq) && seq > maxFgSeq) maxFgSeq = seq;
      }
    }
    const batchNumber = `${fgPrefix}${(maxFgSeq + 1).toString().padStart(4, '0')}`;

    const fgBatch = new FinishedGoodsBatch({
      batchNumber,
      masterProductId: masterProductId,
      masterProductName: masterProductName,
      productionPlanId: plan ? plan._id : null,
      manufacturingBatchId: batch ? batch._id : manufacturingBatchId,
      qcId,
      initialQuantity,
      currentQuantity: initialQuantity,
      manufacturingDate,
      expiryDate
    });

    await fgBatch.save({ session });

    // Update MasterProduct Stock
    masterProduct.totalStockKg += initialQuantity;
    await masterProduct.save({ session });

    // Find and update the sub-products proportionately (optional, based on your logic, but commonly done via logs or MasterProduct sync)
    // For now, we log the addition
    const log = new InventoryLog({
      productId: masterProduct._id.toString(),
      productName: masterProduct.name,
      changeQuantity: initialQuantity,
      type: 'Production Output',
      dateTime: new Date(),
      notes: `Generated FG Batch ${batchNumber} from Plan ${plan.planNumber}`,
    });
    await log.save({ session });

    // Mark plan as COMPLETED
    plan.status = 'COMPLETED';
    await plan.save({ session });

    await session.commitTransaction();
    res.status(201).json({ success: true, data: fgBatch });
  } catch (error) {
    await session.abortTransaction();
    console.error('Error generating Finished Goods:', error);
    res.status(400).json({ success: false, message: error.message || 'Server error' });
  } finally {
    session.endSession();
  }
});

// @desc    Get all Finished Goods Batches
// @route   GET /api/finished-goods
// @access  Private (Admin)
router.get('/', protect, admin, async (req, res) => {
  try {
    const query = {};
    if (req.query.status) query.status = req.query.status;
    if (req.query.masterProductId) query.masterProductId = req.query.masterProductId;

    // Auto-heal: Ensure batches with 0 currentQuantity are marked DEPLETED
    await FinishedGoodsBatch.updateMany(
      { currentQuantity: { $lte: 0 }, status: 'ACTIVE' },
      { $set: { currentQuantity: 0, status: 'DEPLETED' } }
    );

    const batches = await FinishedGoodsBatch.find(query).sort({ createdAt: -1 });
    res.json({ success: true, count: batches.length, data: batches });
  } catch (error) {
    console.error('Error fetching FG batches:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

// @desc    Update FG Batch Status (e.g. Expired, Recalled, or Soft-Deleted)
// @route   PUT /api/finished-goods/:id/status
// @access  Private
router.put('/:id/status', protect, async (req, res) => {
  try {
    const { status } = req.body;
    const batch = await FinishedGoodsBatch.findById(req.params.id);
    if (!batch) return res.status(404).json({ success: false, message: 'Batch not found' });

    // If deleting/depleting/recalled, rollback master product stock
    if ((status === 'DEPLETED' || status === 'RECALLED' || status === 'DELETED') && batch.currentQuantity > 0 && batch.masterProductId) {
      const masterProduct = await MasterProduct.findById(batch.masterProductId);
      if (masterProduct) {
        masterProduct.totalStockKg = Math.max(0, (masterProduct.totalStockKg || 0) - batch.currentQuantity);
        await masterProduct.save();
      }
      batch.currentQuantity = 0;
    }

    // If deleting, permanently remove document and allocations
    if (status === 'DELETED') {
      try {
        const PackagingAllocation = require('../models/PackagingAllocation');
        await PackagingAllocation.deleteMany({ finishedGoodsBatchId: batch._id });
      } catch (allocErr) {
        console.error('Error deleting packaging allocations:', allocErr);
      }
      await FinishedGoodsBatch.findByIdAndDelete(batch._id);
      return res.json({ success: true, message: `Batch ${batch.batchNumber} permanently deleted` });
    }

    batch.status = status;
    await batch.save();

    res.json({ success: true, message: 'Batch updated successfully', data: batch });
  } catch (error) {
    console.error('Error updating FG batch status:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

// @desc    Allocate packaging (convert bulk to packets) -> Pending Stock Approval
// @route   POST /api/finished-goods/:id/allocate
// @access  Private (Admin)
router.post('/:id/allocate', protect, admin, async (req, res) => {
  try {
    const batchId = req.params.id;
    const { allocations } = req.body; // Array of { productId, allocatedKg }
    const PackagingAllocation = require('../models/PackagingAllocation');
    
    const batch = await FinishedGoodsBatch.findById(batchId);
    if (!batch) throw new Error('Finished Goods Batch not found');

    // Guard: Prevent duplicate pending packaging allocations for the same batch
    const existingPending = await PackagingAllocation.findOne({
      finishedGoodsBatchId: batchId,
      status: 'PENDING_STOCK_APPROVAL'
    });
    if (existingPending) {
      return res.status(400).json({
        success: false,
        message: `A packaging allocation (${existingPending.allocationNumber}) is already pending approval for this batch.`
      });
    }

    let totalAllocated = 0;
    for (let alloc of allocations) {
      totalAllocated += Number(alloc.allocatedKg);
    }

    if (totalAllocated > batch.currentQuantity) {
      throw new Error(`Insufficient bulk quantity. Available: ${batch.currentQuantity} kg, Requested: ${totalAllocated} kg`);
    }

    const allocationItems = [];

    for (let alloc of allocations) {
      if (alloc.allocatedKg <= 0) continue;

      const product = await Product.findById(alloc.productId);
      if (!product) throw new Error(`Product not found for id ${alloc.productId}`);

      // Calculate size in KG from packSize string (e.g. '100g' -> 0.1, '1kg' -> 1.0, '50g-1kg' -> 1.0)
      let sizeInKg = 0;
      const lower = product.packSize.toLowerCase().trim();

      if (lower.includes('50') && (lower.includes('1kg') || lower.includes('1 kg') || lower.includes('bag'))) {
        sizeInKg = 1.0;
      } else {
        const kgMatch = /([0-9.]+)\s*kg/.exec(lower);
        if (kgMatch) {
          sizeInKg = parseFloat(kgMatch[1]) || 1.0;
        } else {
          const gMatch = /([0-9.]+)\s*(?:grams|gram|gm|g)/.exec(lower);
          if (gMatch) {
            sizeInKg = (parseFloat(gMatch[1]) || 0) / 1000.0;
          }
        }
      }

      if (sizeInKg <= 0) throw new Error(`Could not parse packSize: ${product.packSize}`);

      const packetCount = Math.floor(alloc.allocatedKg / sizeInKg);

      allocationItems.push({
        productId: product._id,
        packSize: product.packSize,
        packSizeKg: sizeInKg,
        allocatedKg: alloc.allocatedKg,
        calculatedPacketCount: packetCount,
      });
    }
    
    const count = await PackagingAllocation.countDocuments();
    const allocationNumber = `PKG-${new Date().getFullYear()}-${(count + 1).toString().padStart(4, '0')}`;

    const packagingAlloc = new PackagingAllocation({
      allocationNumber,
      finishedGoodsBatchId: batch._id,
      status: 'PENDING_STOCK_APPROVAL',
      allocations: allocationItems,
      totalAllocatedKg: totalAllocated,
      preparedBy: req.user.uid || req.user._id || 'admin',
    });
    
    await packagingAlloc.save();
    
    res.status(201).json({ 
      success: true, 
      message: 'Packaging allocation saved and pending stock approval.',
      data: packagingAlloc 
    });
  } catch (error) {
    console.error('Error allocating packaging:', error);
    res.status(400).json({ success: false, message: error.message || 'Server error' });
  }
});

// @desc    Get pending packaging allocations
// @route   GET /api/finished-goods/allocations/pending
// @access  Private
router.get('/allocations/pending', protect, superAdmin, async (req, res) => {
  try {
    const PackagingAllocation = require('../models/PackagingAllocation');
    const allocations = await PackagingAllocation.find({ status: 'PENDING_STOCK_APPROVAL' })
      .populate('finishedGoodsBatchId')
      .populate('preparedBy', 'name email')
      .populate('allocations.productId', 'name packSize');
    res.json({ success: true, data: allocations });
  } catch (error) {
    console.error('Error fetching pending allocations:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

// @desc    Approve a packaging allocation (Atomic Posting)
// @route   POST /api/finished-goods/allocations/:id/approve
// @access  Private
router.post('/allocations/:id/approve', protect, async (req, res) => {
  const session = await mongoose.startSession();
  session.startTransaction();
  try {
    const PackagingAllocation = require('../models/PackagingAllocation');
    const alloc = await PackagingAllocation.findById(req.params.id).session(session);
    if (!alloc) throw new Error('Allocation not found');
    if (alloc.status !== 'PENDING_STOCK_APPROVAL') {
      throw new Error(`Allocation is not pending (current status: ${alloc.status})`);
    }

    const batch = await FinishedGoodsBatch.findById(alloc.finishedGoodsBatchId).session(session);
    if (!batch) throw new Error('Finished Goods Batch not found');

    if (alloc.totalAllocatedKg > batch.currentQuantity) {
      throw new Error(`Insufficient bulk quantity. Available: ${batch.currentQuantity} kg, Requested: ${alloc.totalAllocatedKg} kg`);
    }

    // Process each product allocation
    for (let item of alloc.allocations) {
      const product = await Product.findById(item.productId).session(session);
      if (product) {
        product.remainingStock += item.calculatedPacketCount;
        await product.save({ session });

        const log = new InventoryLog({
          productId: product._id.toString(),
          productName: product.name,
          changeQuantity: item.calculatedPacketCount,
          type: 'Packaging',
          dateTime: new Date(),
          notes: `Approved packed ${item.calculatedPacketCount} packets (${item.allocatedKg}kg) from Batch ${batch.batchNumber}`,
        });
        await log.save({ session });
      }
    }

    // Deduct from bulk stock
    batch.currentQuantity -= alloc.totalAllocatedKg;
    if (batch.currentQuantity <= 0) {
      batch.currentQuantity = 0;
      batch.status = 'DEPLETED';
    }
    
    // Also deduct from MasterProduct totalStockKg
    const masterProduct = await MasterProduct.findById(batch.masterProductId).session(session);
    if (masterProduct) {
      masterProduct.totalStockKg -= alloc.totalAllocatedKg;
      if (masterProduct.totalStockKg < 0) masterProduct.totalStockKg = 0;
      await masterProduct.save({ session });
    }

    await batch.save({ session });

    // Update allocation status
    alloc.status = 'APPROVED';
    alloc.approvedBy = req.user._id || req.user.uid || 'admin';
    alloc.approvedAt = new Date();
    await alloc.save({ session });

    // Update original ManufacturingBatch status
    if (batch.manufacturingBatchId) {
      const ManufacturingBatch = require('../models/ManufacturingBatch');
      const mBatch = await ManufacturingBatch.findById(batch.manufacturingBatchId).session(session);
      if (mBatch) {
        mBatch.status = 'INVENTORY ADDED';
        await mBatch.save({ session });
      }
    }

    await session.commitTransaction();
    res.json({ success: true, message: 'Stock approved and posted to inventory successfully.', data: alloc });
  } catch (error) {
    await session.abortTransaction();
    console.error('Error approving allocation:', error);
    res.status(400).json({ success: false, message: error.message || 'Server error' });
  } finally {
    session.endSession();
  }
});

// @desc    Return a packaging allocation for correction
// @route   POST /api/finished-goods/allocations/:id/return
// @access  Private
router.post('/allocations/:id/return', protect, superAdmin, async (req, res) => {
  try {
    const { reason } = req.body;
    if (!reason) throw new Error('Reason is required for returning an allocation');

    const PackagingAllocation = require('../models/PackagingAllocation');
    const alloc = await PackagingAllocation.findById(req.params.id);
    if (!alloc) throw new Error('Allocation not found');
    if (alloc.status !== 'PENDING_STOCK_APPROVAL') {
      throw new Error(`Allocation is not pending (current status: ${alloc.status})`);
    }

    alloc.status = 'RETURNED_FOR_CORRECTION';
    alloc.rejectionReason = reason;
    await alloc.save();

    res.json({ success: true, message: 'Allocation returned to packaging operator for correction.', data: alloc });
  } catch (error) {
    console.error('Error returning allocation:', error);
    res.status(400).json({ success: false, message: error.message || 'Server error' });
  }
});


// @desc    Get packaging allocations by manufacturing batch ID
// @route   GET /api/finished-goods/allocations/by-manufacturing-batch/:id
// @access  Private
router.get('/allocations/by-manufacturing-batch/:id', protect, async (req, res) => {
  try {
    const FinishedGoodsBatch = require('../models/FinishedGoodsBatch');
    const PackagingAllocation = require('../models/PackagingAllocation');
    const ManufacturingBatch = require('../models/ManufacturingBatch');
    
    // Strategy 1: Find FinishedGoodsBatch directly linked to this specific manufacturingBatchId
    let fgBatches = await FinishedGoodsBatch.find({ manufacturingBatchId: req.params.id });

    // Strategy 2: If not found, check if manufacturing batch has a productionPlanId
    if (!fgBatches || fgBatches.length === 0) {
      const mBatch = await ManufacturingBatch.findById(req.params.id);
      if (mBatch && mBatch.productionPlanId) {
        fgBatches = await FinishedGoodsBatch.find({ productionPlanId: mBatch.productionPlanId });
      }
    }

    if (!fgBatches || fgBatches.length === 0) {
      return res.json({ success: true, data: [] });
    }

    const fgBatchIds = fgBatches.map(b => b._id);
    const allocations = await PackagingAllocation.find({ finishedGoodsBatchId: { $in: fgBatchIds } })
      .populate('finishedGoodsBatchId')
      .populate('preparedBy', 'name email')
      .populate('allocations.productId', 'name packSize')
      .sort({ createdAt: -1 });
      
    res.json({ success: true, data: allocations });
  } catch (error) {
    console.error('Error fetching allocations by manufacturing batch:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

// @desc    Get packaging allocations by Finished Goods Batch ID (Packaging History)
// @route   GET /api/finished-goods/allocations/by-fg-batch/:id
// @access  Private (Admin)
router.get('/allocations/by-fg-batch/:id', protect, admin, async (req, res) => {
  try {
    const PackagingAllocation = require('../models/PackagingAllocation');
    const Product = require('../models/Product');

    const allocations = await PackagingAllocation.find({ finishedGoodsBatchId: req.params.id })
      .populate('preparedBy', 'name email')
      .populate('approvedBy', 'name email')
      .populate('allocations.productId', 'name packSize price')
      .sort({ createdAt: -1 });

    // Format and handle backward compatibility
    const formatted = await Promise.all(allocations.map(async (doc) => {
      const a = doc.toObject();
      if (!a.allocations || a.allocations.length === 0) {
        const pid = doc.get('productId');
        const p = pid ? await Product.findById(pid) : null;
        const kg = doc.get('allocatedQuantityKg') || a.totalAllocatedKg || 0;
        const pkts = doc.get('packetCount') || 0;
        a.allocations = [{
          productId: p ? { name: p.name, packSize: p.packSize } : { name: pid || 'Packed Product', packSize: '' },
          packSize: p?.packSize || '',
          allocatedKg: kg,
          calculatedPacketCount: pkts,
        }];
      }
      return a;
    }));

    res.json({ success: true, data: formatted });
  } catch (error) {
    console.error('Error fetching allocations by FG batch:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

// @desc    Permanently delete a Finished Goods Batch and adjust inventory
// @route   DELETE /api/finished-goods/:id
// @access  Private
router.delete('/:id', protect, async (req, res) => {
  try {
    const fgBatch = await FinishedGoodsBatch.findById(req.params.id);
    if (!fgBatch) {
      return res.status(404).json({ success: false, message: 'Finished goods batch not found' });
    }

    // Deduct remaining bulk powder stock from MasterProduct if currentQuantity > 0
    if (fgBatch.currentQuantity > 0 && fgBatch.masterProductId) {
      const masterProduct = await MasterProduct.findById(fgBatch.masterProductId);
      if (masterProduct) {
        masterProduct.totalStockKg = Math.max(0, (masterProduct.totalStockKg || 0) - fgBatch.currentQuantity);
        await masterProduct.save();

        try {
          const log = new InventoryLog({
            productId: masterProduct._id.toString(),
            productName: masterProduct.name,
            changeQuantity: -fgBatch.currentQuantity,
            type: 'Stock Write-Off / Removal',
            dateTime: new Date(),
            notes: `Batch ${fgBatch.batchNumber} permanently deleted by ${req.user ? (req.user.name || req.user.email || req.user.id) : 'User'}`,
          });
          await log.save();
        } catch (logErr) {
          console.error('Failed to write inventory log on batch delete:', logErr);
        }
      }
    }

    // Delete associated packaging allocations if any
    try {
      const PackagingAllocation = require('../models/PackagingAllocation');
      await PackagingAllocation.deleteMany({ finishedGoodsBatchId: fgBatch._id });
    } catch (allocErr) {
      console.error('Error deleting packaging allocations:', allocErr);
    }

    // Permanently remove the batch document
    await FinishedGoodsBatch.findByIdAndDelete(fgBatch._id);

    res.json({
      success: true,
      message: `Batch ${fgBatch.batchNumber} permanently deleted successfully`
    });
  } catch (error) {
    console.error('Error deleting finished goods batch:', error);
    res.status(500).json({ success: false, message: error.message || 'Server error' });
  }
});

module.exports = router;
