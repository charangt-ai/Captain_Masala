const express = require('express');
const router = express.Router();
const mongoose = require('mongoose');
const { protect, admin } = require('../middleware/auth');
const FinishedGoodsBatch = require('../models/FinishedGoodsBatch');
const MasterProduct = require('../models/MasterProduct');
const ManufacturingBatch = require('../models/ManufacturingBatch');
const PackagingAllocation = require('../models/PackagingAllocation');
const ProductionPlan = require('../models/ProductionPlan');
const InventoryLog = require('../models/InventoryLog');
const Product = require('../models/Product');

function parsePackSizeKg(packSizeStr) {
  if (!packSizeStr) return 0;
  const lower = String(packSizeStr).toLowerCase().trim();

  // Compound bags like "50g-1kg" or "50g - 1 kg bag"
  if (lower.includes('50') && (lower.includes('1kg') || lower.includes('1 kg'))) {
    return 1.0;
  }

  const kgMatch = /([0-9.]+)\s*kg/.exec(lower);
  if (kgMatch) {
    return parseFloat(kgMatch[1]) || 0;
  }

  const gMatch = /([0-9.]+)\s*(?:grams|gram|gm|g)/.exec(lower);
  if (gMatch) {
    return (parseFloat(gMatch[1]) || 0) / 1000.0;
  }

  return 0;
}

function getRequestUserId(req) {
  return (req.user && (req.user.id || req.user._id || req.user.uid)) || 'admin';
}

async function generateFgBatchNumber(session) {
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
  return `${fgPrefix}${(maxFgSeq + 1).toString().padStart(4, '0')}`;
}

async function generateAllocationNumber(session) {
  const year = new Date().getFullYear();
  const pkgPrefix = `PKG-${year}-`;
  const docs = await PackagingAllocation.find(
    { allocationNumber: new RegExp(`^${pkgPrefix}`) },
    { allocationNumber: 1 }
  ).session(session);

  let maxSeq = 0;
  for (const doc of docs) {
    if (doc.allocationNumber) {
      const parts = doc.allocationNumber.split('-');
      const seq = parseInt(parts[parts.length - 1], 10);
      if (!isNaN(seq) && seq > maxSeq) maxSeq = seq;
    }
  }
  return `${pkgPrefix}${(maxSeq + 1).toString().padStart(4, '0')}`;
}

// @desc    Generate Finished Goods Batch from a passed QC / Manufacturing Batch
// @route   POST /api/finished-goods
// @access  Private (Admin)
router.post('/', protect, admin, async (req, res) => {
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

    if (batch) {
      const existingFg = await FinishedGoodsBatch.findOne({ manufacturingBatchId: batch._id }).session(session);
      if (existingFg) {
        await session.commitTransaction();
        return res.status(200).json({ success: true, data: existingFg });
      }
    }

    const masterProductId = batch ? batch.targetProductId : (plan ? plan.masterProductId : null);
    const masterProductName = batch ? batch.targetProductName : (plan ? plan.masterProductName : 'Product');

    if (!masterProductId) {
      throw new Error('Target master product not found for this batch.');
    }

    const masterProduct = await MasterProduct.findById(masterProductId).session(session);
    if (!masterProduct) throw new Error('Master product not found');

    const qty = Number(initialQuantity) || (batch ? batch.finalOutputWeight : 0) || (plan ? plan.plannedBatchSize : 0);
    if (qty <= 0) {
      throw new Error('Initial quantity must be greater than 0 kg');
    }

    const batchNumber = await generateFgBatchNumber(session);

    const fgBatch = new FinishedGoodsBatch({
      batchNumber,
      masterProductId,
      masterProductName,
      productionPlanId: plan ? plan._id : null,
      manufacturingBatchId: batch ? batch._id : (manufacturingBatchId || null),
      qcId: qcId || null,
      initialQuantity: qty,
      currentQuantity: qty,
      manufacturingDate: manufacturingDate ? new Date(manufacturingDate) : new Date(),
      expiryDate: expiryDate ? new Date(expiryDate) : new Date(Date.now() + 365 * 24 * 60 * 60 * 1000)
    });

    await fgBatch.save({ session });

    // Update MasterProduct Stock
    masterProduct.totalStockKg = Number(((masterProduct.totalStockKg || 0) + qty).toFixed(4));
    await masterProduct.save({ session });

    const sourceLabel = batch ? `Batch ${batch.batchNumber || batch._id}` : (plan ? `Plan ${plan.planNumber}` : 'Direct Entry');
    const log = new InventoryLog({
      productId: masterProduct._id.toString(),
      productName: masterProduct.name,
      changeQuantity: qty,
      type: 'Production Output',
      dateTime: new Date(),
      notes: `Generated FG Batch ${batchNumber} from ${sourceLabel}`,
    });
    await log.save({ session });

    if (plan) {
      plan.status = 'COMPLETED';
      await plan.save({ session });
    }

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

// @desc    Find or create Finished Goods Batch for a QC-passed Manufacturing Batch (no Production Plan needed)
// @route   POST /api/finished-goods/from-batch/:batchId
// @access  Private (Admin)
router.post('/from-batch/:batchId', protect, admin, async (req, res) => {
  const session = await mongoose.startSession();
  session.startTransaction();

  try {
    const batchId = req.params.batchId;
    let fgBatch = await FinishedGoodsBatch.findOne({ manufacturingBatchId: batchId }).session(session);
    if (fgBatch) {
      await session.commitTransaction();
      return res.json({ success: true, data: fgBatch });
    }

    const mBatch = await ManufacturingBatch.findById(batchId).session(session);
    if (!mBatch) {
      throw new Error('Manufacturing batch not found');
    }

    if (mBatch.status !== 'QC_PASSED' && mBatch.status !== 'INVENTORY ADDED' && mBatch.qcStatus !== 'PASSED') {
      throw new Error('Manufacturing batch must pass Quality Control before packaging allocation.');
    }

    const masterProduct = await MasterProduct.findById(mBatch.targetProductId).session(session);
    if (!masterProduct) {
      throw new Error('Master product not found for this batch');
    }

    const qty = Number(mBatch.finalOutputWeight) || 0;
    if (qty <= 0) {
      throw new Error('Batch output weight must be greater than 0 kg');
    }

    const batchNumber = await generateFgBatchNumber(session);

    fgBatch = new FinishedGoodsBatch({
      batchNumber,
      masterProductId: mBatch.targetProductId,
      masterProductName: mBatch.targetProductName || masterProduct.name,
      productionPlanId: mBatch.productionPlanId || null,
      manufacturingBatchId: mBatch._id,
      initialQuantity: qty,
      currentQuantity: qty,
      manufacturingDate: mBatch.timestamp || new Date(),
      expiryDate: new Date(Date.now() + 365 * 24 * 60 * 60 * 1000)
    });
    await fgBatch.save({ session });

    // Credit bulk stock only if this batch wasn't already credited before
    if (!mBatch.addedToInventory) {
      masterProduct.totalStockKg = Number(((masterProduct.totalStockKg || 0) + qty).toFixed(4));
      await masterProduct.save({ session });

      const log = new InventoryLog({
        productId: masterProduct._id.toString(),
        productName: masterProduct.name,
        changeQuantity: qty,
        type: 'Production Output',
        dateTime: new Date(),
        notes: `Generated FG Batch ${batchNumber} from Manufacturing Batch ${mBatch.batchNumber || mBatch._id}`,
      });
      await log.save({ session });
    }

    await session.commitTransaction();
    res.status(201).json({ success: true, data: fgBatch });
  } catch (error) {
    await session.abortTransaction();
    console.error('Error resolving FG batch from manufacturing batch:', error);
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
    if (req.query.manufacturingBatchId) query.manufacturingBatchId = req.query.manufacturingBatchId;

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

// @desc    Allocate packaging (convert bulk to packets), optionally auto-approving in one atomic transaction
// @route   POST /api/finished-goods/:id/allocate
// @access  Private (Admin)
router.post('/:id/allocate', protect, admin, async (req, res) => {
  const session = await mongoose.startSession();
  session.startTransaction();

  try {
    const batchId = req.params.id;
    const { allocations, autoApprove } = req.body;

    if (!Array.isArray(allocations) || allocations.length === 0) {
      throw new Error('No packaging allocations provided.');
    }

    const batch = await FinishedGoodsBatch.findById(batchId).session(session);
    if (!batch) throw new Error('Finished Goods Batch not found');

    // Only enforce duplicate-pending guard when creating a new pending allocation (not autoApprove)
    if (!autoApprove) {
      const existingPending = await PackagingAllocation.findOne({
        finishedGoodsBatchId: batchId,
        status: 'PENDING_STOCK_APPROVAL'
      }).session(session);
      if (existingPending) {
        await session.abortTransaction();
        return res.status(400).json({
          success: false,
          message: `A packaging allocation (${existingPending.allocationNumber}) is already pending approval for this batch.`
        });
      }
    }

    const allocationItems = [];
    let totalAllocated = 0;

    for (const alloc of allocations) {
      const rawKg = Number(alloc.allocatedKg) || 0;
      const rawPackets = parseInt(alloc.packetCount, 10) || 0;
      if (rawKg <= 0 && rawPackets <= 0) continue;

      const product = await Product.findById(alloc.productId).session(session);
      if (!product) throw new Error(`Product not found for id ${alloc.productId}`);

      const sizeInKg = parsePackSizeKg(product.packSize);
      if (sizeInKg <= 0) throw new Error(`Could not parse packSize: ${product.packSize}`);

      const packetCount = rawPackets > 0
        ? rawPackets
        : Math.floor((rawKg / sizeInKg) + 1e-9);

      if (packetCount <= 0) continue;

      // Use exact convertible weight so partial leftover grams are not lost from bulk stock
      const actualAllocatedKg = Number((packetCount * sizeInKg).toFixed(4));
      totalAllocated = Number((totalAllocated + actualAllocatedKg).toFixed(4));

      allocationItems.push({
        productId: product._id,
        packSize: product.packSize,
        packSizeKg: sizeInKg,
        allocatedKg: actualAllocatedKg,
        calculatedPacketCount: packetCount,
      });
    }

    if (allocationItems.length === 0 || totalAllocated <= 0) {
      throw new Error('Please allocate at least 1 whole packet.');
    }

    if (totalAllocated > batch.currentQuantity + 1e-6) {
      throw new Error(`Insufficient bulk quantity. Available: ${batch.currentQuantity} kg, Requested: ${totalAllocated} kg`);
    }

    const allocationNumber = await generateAllocationNumber(session);
    const userId = getRequestUserId(req);

    const packagingAlloc = new PackagingAllocation({
      allocationNumber,
      finishedGoodsBatchId: batch._id,
      status: autoApprove ? 'APPROVED' : 'PENDING_STOCK_APPROVAL',
      allocations: allocationItems,
      totalAllocatedKg: totalAllocated,
      preparedBy: userId,
      ...(autoApprove ? { approvedBy: userId, approvedAt: new Date() } : {}),
    });

    await packagingAlloc.save({ session });

    if (autoApprove) {
      for (const item of allocationItems) {
        const product = await Product.findById(item.productId).session(session);
        if (product) {
          product.remainingStock = (product.remainingStock || 0) + item.calculatedPacketCount;
          await product.save({ session });

          const log = new InventoryLog({
            productId: product._id.toString(),
            productName: product.name,
            changeQuantity: item.calculatedPacketCount,
            type: 'Packaging',
            dateTime: new Date(),
            notes: `Packed ${item.calculatedPacketCount} packets (${item.allocatedKg}kg) from Batch ${batch.batchNumber}`,
          });
          await log.save({ session });
        }
      }

      batch.currentQuantity = Number((batch.currentQuantity - totalAllocated).toFixed(4));
      if (batch.currentQuantity <= 0.0001) {
        batch.currentQuantity = 0;
        batch.status = 'DEPLETED';
      }
      await batch.save({ session });

      if (batch.masterProductId) {
        const masterProduct = await MasterProduct.findById(batch.masterProductId).session(session);
        if (masterProduct) {
          masterProduct.totalStockKg = Math.max(0, Number(((masterProduct.totalStockKg || 0) - totalAllocated).toFixed(4)));
          await masterProduct.save({ session });
        }
      }

      if (batch.manufacturingBatchId) {
        const mBatch = await ManufacturingBatch.findById(batch.manufacturingBatchId).session(session);
        if (mBatch) {
          mBatch.addedToInventory = true;
          mBatch.status = 'INVENTORY ADDED';
          await mBatch.save({ session });
        }
      }
    }

    await session.commitTransaction();
    res.status(201).json({
      success: true,
      autoApproved: Boolean(autoApprove),
      message: autoApprove
        ? 'Packets allocated and retail inventory updated successfully.'
        : 'Packaging allocation saved and pending stock approval.',
      data: packagingAlloc
    });
  } catch (error) {
    await session.abortTransaction();
    console.error('Error allocating packaging:', error);
    res.status(400).json({ success: false, message: error.message || 'Server error' });
  } finally {
    session.endSession();
  }
});

// @desc    Get pending packaging allocations
// @route   GET /api/finished-goods/allocations/pending
// @access  Private (Admin)
router.get('/allocations/pending', protect, admin, async (req, res) => {
  try {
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
// @access  Private (Admin)
router.post('/allocations/:id/approve', protect, admin, async (req, res) => {
  const session = await mongoose.startSession();
  session.startTransaction();
  try {
    const alloc = await PackagingAllocation.findById(req.params.id).session(session);
    if (!alloc) throw new Error('Allocation not found');
    if (alloc.status !== 'PENDING_STOCK_APPROVAL') {
      throw new Error(`Allocation is not pending (current status: ${alloc.status})`);
    }

    const batch = await FinishedGoodsBatch.findById(alloc.finishedGoodsBatchId).session(session);
    if (!batch) throw new Error('Finished Goods Batch not found');

    if (alloc.totalAllocatedKg > batch.currentQuantity + 1e-6) {
      throw new Error(`Insufficient bulk quantity. Available: ${batch.currentQuantity} kg, Requested: ${alloc.totalAllocatedKg} kg`);
    }

    for (const item of alloc.allocations) {
      const product = await Product.findById(item.productId).session(session);
      if (product) {
        product.remainingStock = (product.remainingStock || 0) + item.calculatedPacketCount;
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

    batch.currentQuantity = Number((batch.currentQuantity - alloc.totalAllocatedKg).toFixed(4));
    if (batch.currentQuantity <= 0.0001) {
      batch.currentQuantity = 0;
      batch.status = 'DEPLETED';
    }

    const masterProduct = await MasterProduct.findById(batch.masterProductId).session(session);
    if (masterProduct) {
      masterProduct.totalStockKg = Math.max(0, Number(((masterProduct.totalStockKg || 0) - alloc.totalAllocatedKg).toFixed(4)));
      await masterProduct.save({ session });
    }

    await batch.save({ session });

    alloc.status = 'APPROVED';
    alloc.approvedBy = getRequestUserId(req);
    alloc.approvedAt = new Date();
    await alloc.save({ session });

    if (batch.manufacturingBatchId) {
      const mBatch = await ManufacturingBatch.findById(batch.manufacturingBatchId).session(session);
      if (mBatch) {
        mBatch.addedToInventory = true;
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
// @access  Private (Admin)
router.post('/allocations/:id/return', protect, admin, async (req, res) => {
  try {
    const { reason } = req.body;
    if (!reason) throw new Error('Reason is required for returning an allocation');

    const alloc = await PackagingAllocation.findById(req.params.id);
    if (!alloc) throw new Error('Allocation not found');
    if (alloc.status !== 'PENDING_STOCK_APPROVAL') {
      throw new Error(`Allocation is not pending (current status: ${alloc.status})`);
    }

    alloc.status = 'RETURNED_FOR_CORRECTION';
    alloc.rejectionReason = reason;
    await alloc.save();

    res.json({ success: true, message: 'Allocation returned for correction.', data: alloc });
  } catch (error) {
    console.error('Error returning allocation:', error);
    res.status(400).json({ success: false, message: error.message || 'Server error' });
  }
});

// @desc    Delete/cancel an unapproved packaging allocation
// @route   DELETE /api/finished-goods/allocations/:id
// @access  Private (Admin)
router.delete('/allocations/:id', protect, admin, async (req, res) => {
  try {
    const alloc = await PackagingAllocation.findById(req.params.id);
    if (!alloc) return res.status(404).json({ success: false, message: 'Allocation not found' });
    if (alloc.status === 'APPROVED') {
      return res.status(400).json({ success: false, message: 'Cannot delete an already approved allocation.' });
    }
    await PackagingAllocation.findByIdAndDelete(alloc._id);
    res.json({ success: true, message: 'Pending allocation cancelled.' });
  } catch (error) {
    console.error('Error cancelling allocation:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

// @desc    Get packaging allocations by manufacturing batch ID
// @route   GET /api/finished-goods/allocations/by-manufacturing-batch/:id
// @access  Private
router.get('/allocations/by-manufacturing-batch/:id', protect, async (req, res) => {
  try {
    let fgBatches = await FinishedGoodsBatch.find({ manufacturingBatchId: req.params.id });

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
