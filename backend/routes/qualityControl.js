const express = require('express');
const router = express.Router();
const mongoose = require('mongoose');
const { protect, admin } = require('../middleware/auth');
const QualityControl = require('../models/QualityControl');
const ProductionPlan = require('../models/ProductionPlan');
const ManufacturingBatch = require('../models/ManufacturingBatch');
const FinishedGoodsBatch = require('../models/FinishedGoodsBatch');
const MasterProduct = require('../models/MasterProduct');
const InventoryLog = require('../models/InventoryLog');

// @desc    Submit QC results for a batch
// @route   POST /api/quality-control
// @access  Private (Admin / QC Inspector / Super Admin)
router.post('/', protect, admin, async (req, res) => {
  const session = await mongoose.startSession();
  session.startTransaction();

  try {
    const {
      productionPlanId,
      manufacturingBatchId,
      parameters,
      overallResult,
      batchWeight,
      sampleSize,
      remarks,
      rejectionReason
    } = req.body;

    let plan = null;
    if (productionPlanId && mongoose.Types.ObjectId.isValid(productionPlanId)) {
      plan = await ProductionPlan.findById(productionPlanId).session(session);
    }

    // Resilient ManufacturingBatch lookup
    let batch = null;
    if (manufacturingBatchId) {
      if (mongoose.Types.ObjectId.isValid(manufacturingBatchId)) {
        batch = await ManufacturingBatch.findById(manufacturingBatchId).session(session);
      }
      if (!batch) {
        batch = await ManufacturingBatch.findOne({
          $or: [
            { _id: manufacturingBatchId },
            { id: manufacturingBatchId },
            { batchNumber: manufacturingBatchId }
          ]
        }).session(session);
      }
    }
    if (!batch && plan && plan._id) {
      batch = await ManufacturingBatch.findOne({ productionPlanId: plan._id }).session(session);
    }
    if (!batch && plan && plan.manufacturingBatchId) {
      batch = await ManufacturingBatch.findById(plan.manufacturingBatchId).session(session);
    }
    if (!batch && plan && plan.masterProductId) {
      batch = await ManufacturingBatch.findOne({ targetProductId: plan.masterProductId }).sort({ createdAt: -1 }).session(session);
    }

    if (!batch) {
      throw new Error('Manufacturing batch was not found. Please ensure the manufacturing batch exists before QC approval.');
    }

    const masterProductId = batch.targetProductId || (plan ? plan.masterProductId : null);
    const masterProductName = batch.targetProductName || (plan ? plan.masterProductName : 'Product');

    if (!masterProductId) {
      throw new Error('Target product information is missing for this batch.');
    }

    // Determine actual output weight
    const parsedBatchWeight = Number(batchWeight);
    const finalYield = (parsedBatchWeight && parsedBatchWeight > 0)
      ? parsedBatchWeight
      : (batch.finalOutputWeight && batch.finalOutputWeight > 0 ? batch.finalOutputWeight : ((plan && plan.plannedBatchSize) || 0));

    if (finalYield <= 0) {
      throw new Error('Final batch weight must be greater than 0 kg');
    }

    // Sync weight back to batch if updated during QC
    if (parsedBatchWeight && parsedBatchWeight > 0 && parsedBatchWeight !== batch.finalOutputWeight) {
      batch.finalOutputWeight = parsedBatchWeight;
    }

    const year = new Date().getFullYear();
    const qcPrefix = `QC-${year}-`;
    // Generate resilient sequence numbers for QC
    const allYearQc = await QualityControl.find(
      { qcNumber: new RegExp(`^${qcPrefix}`) },
      { qcNumber: 1 }
    ).session(session);

    let maxQcSeq = 0;
    for (const q of allYearQc) {
      if (q.qcNumber) {
        const parts = q.qcNumber.split('-');
        const seq = parseInt(parts[parts.length - 1], 10);
        if (!isNaN(seq) && seq > maxQcSeq) maxQcSeq = seq;
      }
    }
    const qcNumber = `${qcPrefix}${(maxQcSeq + 1).toString().padStart(3, '0')}`;

    const qc = new QualityControl({
      qcNumber,
      productionPlanId: plan ? plan._id : null,
      manufacturingBatchId: batch._id,
      masterProductId: masterProductId,
      masterProductName: masterProductName,
      parameters: parameters || [],
      overallResult: overallResult || 'PENDING',
      batchWeight: finalYield,
      sampleSize: Number(sampleSize) || 0,
      inspectedById: req.user.id || req.user._id,
      inspectedByName: req.user.name || req.user.email || 'Inspector',
      inspectedAt: Date.now(),
      remarks,
      rejectionReason: overallResult === 'FAILED' ? rejectionReason : ''
    });

    await qc.save({ session });

    // Update Plan and Batch Status
    if (overallResult === 'PASSED' || overallResult === 'CONDITIONAL_PASS') {
      // 1. Auto-create Finished Goods Batch
      const masterProduct = await MasterProduct.findById(masterProductId).session(session);
      if (!masterProduct) throw new Error('Master product not found');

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
      const fgBatchNumber = `${fgPrefix}${(maxFgSeq + 1).toString().padStart(4, '0')}`;

      const fgBatch = new FinishedGoodsBatch({
        batchNumber: fgBatchNumber,
        masterProductId: masterProductId,
        masterProductName: masterProductName,
        productionPlanId: plan ? plan._id : null,
        manufacturingBatchId: batch._id,
        qcId: qc._id,
        initialQuantity: finalYield,
        currentQuantity: finalYield,
        manufacturingDate: new Date(),
        expiryDate: new Date(Date.now() + 365 * 24 * 60 * 60 * 1000) // 1 year expiry
      });
      await fgBatch.save({ session });

      // 2. Update Master Product Stock
      masterProduct.totalStockKg += finalYield;
      await masterProduct.save({ session });

      // 3. Create Inventory Log
      const log = new InventoryLog({
        productId: masterProduct._id.toString(),
        productName: masterProduct.name,
        changeQuantity: finalYield,
        type: 'Production Output',
        dateTime: new Date(),
        notes: `Generated FG Batch ${fgBatchNumber} automatically from passed QC ${qc.qcNumber}`,
      });
      await log.save({ session });

      // 4. Update statuses
      if (plan) {
        plan.status = 'COMPLETED';
      }
      batch.status = 'QC_PASSED';
      batch.qcStatus = 'PASSED';
    } else if (overallResult === 'FAILED') {
      if (plan) {
        plan.status = 'QC_FAILED';
      }
      batch.status = 'QC_FAILED';
      batch.qcStatus = 'FAILED';
    }
    
    if (plan) {
      plan.qualityControlId = qc._id;
      plan.manufacturingBatchId = batch._id;
      await plan.save({ session });
    }
    await batch.save({ session });

    await session.commitTransaction();
    res.status(201).json({ success: true, message: 'QC results submitted successfully', data: qc });
  } catch (error) {
    await session.abortTransaction();
    console.error('Error submitting QC:', error);
    res.status(400).json({ success: false, message: error.message || 'Server error' });
  } finally {
    session.endSession();
  }
});

// @desc    Get all QC records
// @route   GET /api/quality-control
// @access  Private (Admin)
router.get('/', protect, admin, async (req, res) => {
  try {
    const query = {};
    if (req.query.overallResult) query.overallResult = req.query.overallResult;

    const qcs = await QualityControl.find(query).sort({ createdAt: -1 });
    res.json({ success: true, count: qcs.length, data: qcs });
  } catch (error) {
    console.error('Error fetching QC records:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

// @desc    Get QC by Plan ID
// @route   GET /api/quality-control/plan/:planId
// @access  Private (Admin)
router.get('/plan/:planId', protect, admin, async (req, res) => {
  try {
    const qc = await QualityControl.findOne({ productionPlanId: req.params.planId });
    if (!qc) return res.status(404).json({ success: false, message: 'QC record not found for this plan' });
    res.json({ success: true, data: qc });
  } catch (error) {
    console.error('Error fetching QC by plan:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

module.exports = router;
