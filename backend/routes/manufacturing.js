const express = require('express');
const router = express.Router();
const { protect } = require('../middleware/auth');
const ManufacturingBatch = require('../models/ManufacturingBatch');
const MasterProduct = require('../models/MasterProduct');
const Product = require('../models/Product');
const InventoryLog = require('../models/InventoryLog');
const Recipe = require('../models/Recipe');
const RawMaterial = require('../models/RawMaterial');
const ProductionPlan = require('../models/ProductionPlan');

// @desc    Get recipe for a production plan
// @route   GET /api/manufacturing/plan-recipe/:planId
// @access  Private
router.get('/plan-recipe/:planId', protect, async (req, res) => {
  try {
    const plan = await ProductionPlan.findById(req.params.planId)
      .populate('recipeId')
      .lean();

    if (!plan) {
      return res.status(404).json({ success: false, message: 'Production plan not found' });
    }

    let recipe = plan.recipeId;

    // Fallback 1: If recipe is not populated or is null, find by productId
    if (!recipe || typeof recipe !== 'object') {
      recipe = await Recipe.findOne({ productId: plan.masterProductId }).lean();
    }

    const ingredients = [];

    if (recipe && recipe.ingredients && recipe.ingredients.length > 0) {
      const scale = (recipe.baseBatchSize && recipe.baseBatchSize > 0)
        ? (plan.plannedBatchSize / recipe.baseBatchSize)
        : 1;

      for (const item of recipe.ingredients) {
        let rawMat = null;
        if (item.rawMaterialId) {
          rawMat = await RawMaterial.findById(item.rawMaterialId).lean();
        }
        if (rawMat) {
          ingredients.push({
            rawMaterialId: rawMat._id,
            name: rawMat.name,
            requiredQuantity: Number(((item.requiredQuantity || 0) * scale).toFixed(2)),
            availableStock: rawMat.currentStock || 0,
            unit: rawMat.unit || 'kg',
            costPerUnit: rawMat.costPerUnit || 0,
            gst: rawMat.gst || 0
          });
        }
      }
    }

    // Fallback 2: If ingredients array is still empty, fallback to plan.plannedIngredients
    if (ingredients.length === 0 && plan.plannedIngredients && plan.plannedIngredients.length > 0) {
      for (const ing of plan.plannedIngredients) {
        let rawMat = null;
        if (ing.rawMaterialId) {
          rawMat = await RawMaterial.findById(ing.rawMaterialId).lean();
        }
        ingredients.push({
          rawMaterialId: ing.rawMaterialId || (rawMat ? rawMat._id : null),
          name: ing.rawMaterialName || (rawMat ? rawMat.name : 'Raw Material'),
          requiredQuantity: ing.requiredQuantity || 0,
          availableStock: rawMat ? rawMat.currentStock : (ing.availableStock || 0),
          unit: rawMat ? (rawMat.unit || 'kg') : 'kg',
          costPerUnit: rawMat ? (rawMat.costPerUnit || 0) : 0,
          gst: rawMat ? (rawMat.gst || 0) : 0
        });
      }
    }

    res.status(200).json({
      success: true,
      data: {
        planNumber: plan.planNumber,
        masterProductId: plan.masterProductId,
        masterProductName: plan.masterProductName,
        plannedBatchSize: plan.plannedBatchSize,
        baseBatchSize: (recipe && recipe.baseBatchSize) ? recipe.baseBatchSize : plan.plannedBatchSize,
        ingredients: ingredients
      }
    });
  } catch (error) {
    console.error('Error fetching plan recipe:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

// @desc    Submit a new manufacturing batch
// @route   POST /api/manufacturing/batch
// @access  Private
router.post('/batch', protect, async (req, res) => {
  const session = await ManufacturingBatch.startSession();
  session.startTransaction();

  try {
    const batchData = { ...req.body };

    // Auto-generate batch number if none provided
    if (!batchData.batchNumber) {
      const year = new Date().getFullYear();
      const prefix = `MFG-${year}-`;
      const lastBatch = await ManufacturingBatch.findOne({ batchNumber: new RegExp(`^${prefix}`) })
        .sort({ batchNumber: -1 })
        .session(session);
      
      let nextSeq = 1;
      if (lastBatch && lastBatch.batchNumber) {
        const parts = lastBatch.batchNumber.split('-');
        const parsed = parseInt(parts[parts.length - 1], 10);
        if (!isNaN(parsed)) nextSeq = parsed + 1;
      }
      batchData.batchNumber = `${prefix}${nextSeq.toString().padStart(4, '0')}`;
    }

    // Default status to QC_PENDING so it seamlessly appears in Quality Control
    if (!batchData.status || batchData.status === 'PENDING APPROVAL') {
      batchData.status = 'QC_PENDING';
      batchData.qcStatus = 'PENDING';
    }

    const batch = new ManufacturingBatch(batchData);

    if (batch.rawMaterials && batch.rawMaterials.length > 0) {
      for (const item of batch.rawMaterials) {
        if (!item.name || !item.quantity || item.quantity <= 0) continue;
        
        const rawMat = await RawMaterial.findOne({ name: item.name }).session(session);
        
        if (!rawMat) {
          throw new Error(`Raw material not found: ${item.name}`);
        }

        if (rawMat.currentStock < item.quantity) {
          throw new Error(`Insufficient stock for ${item.name}. Available: ${rawMat.currentStock}, Required: ${item.quantity}`);
        }

        rawMat.currentStock -= item.quantity;
        await rawMat.save({ session });

        const logEntry = new InventoryLog({
          productId: rawMat._id.toString(),
          productName: rawMat.name,
          changeQuantity: -item.quantity,
          type: 'Consumption',
          notes: `Consumed in Manufacturing Batch (${batch.batchNumber}) for: ${batch.targetProductName}`,
          dateTime: new Date(),
        });
        await logEntry.save({ session });
      }
    }

    await batch.save({ session });
    
    if (batch.productionPlanId) {
      const ProductionPlan = require('../models/ProductionPlan');
      const plan = await ProductionPlan.findById(batch.productionPlanId).session(session);
      if (plan) {
        plan.manufacturingBatchId = batch._id;
        plan.status = 'QC_PENDING';
        await plan.save({ session });
      }
    }

    await session.commitTransaction();
    session.endSession();

    res.status(201).json({ success: true, data: batch });
  } catch (error) {
    await session.abortTransaction();
    session.endSession();
    console.error('Error creating manufacturing batch:', error);
    res.status(500).json({ success: false, message: error.message || 'Server error' });
  }
});

// @desc    Get manufacturing batches by month and year
// @route   GET /api/manufacturing/batches
// @access  Private
router.get('/batches', protect, async (req, res) => {
  try {
    const { month, year } = req.query;
    let query = {};
    
    if (month && year) {
      const startDate = new Date(year, month - 1, 1);
      const endDate = new Date(year, month, 0, 23, 59, 59, 999);
      query.timestamp = { $gte: startDate, $lte: endDate };
    }
    
    const batches = await ManufacturingBatch.find(query).sort({ timestamp: -1 });
    res.json({ success: true, count: batches.length, data: batches });
  } catch (error) {
    console.error('Error fetching manufacturing batches:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

// @desc    Delete a manufacturing batch and rollback inventory
// @route   DELETE /api/manufacturing/batch/:id
// @access  Private (Super Admin only typically, handled by auth middleware or frontend)
router.delete('/batch/:id', protect, async (req, res) => {
  const session = await MasterProduct.startSession();
  session.startTransaction();

  try {
    const batchId = req.params.id;
    const batch = await ManufacturingBatch.findById(batchId).session(session);
    
    if (!batch) {
      throw new Error('Batch not found');
    }

    // Rollback Master Product stock ONLY if it was added to inventory
    if (batch.addedToInventory) {
      const masterProduct = await MasterProduct.findById(batch.targetProductId).session(session);
      if (masterProduct) {
        masterProduct.totalStockKg -= batch.finalOutputWeight;
        await masterProduct.save({ session });
      }
    }

    // ALWAYS Rollback Raw Materials since they are deducted on creation
    if (batch.rawMaterials && batch.rawMaterials.length > 0) {
      for (const rm of batch.rawMaterials) {
        const rawMatDoc = await RawMaterial.findOne({ name: rm.name }).session(session);
        if (rawMatDoc) {
          rawMatDoc.currentStock += rm.quantity; // Add back the consumed stock
          await rawMatDoc.save({ session });
        }
      }
    } else if (batch.rawMaterialName && batch.rawMaterialQuantity) {
      const rawMatDoc = await RawMaterial.findOne({ name: batch.rawMaterialName }).session(session);
      if (rawMatDoc) {
        rawMatDoc.currentStock += batch.rawMaterialQuantity; // Add back the consumed stock
        await rawMatDoc.save({ session });
      }
    }

    await ManufacturingBatch.findByIdAndDelete(batchId).session(session);

    await session.commitTransaction();
    session.endSession();

    res.json({ success: true, message: 'Batch deleted and inventory rolled back' });
  } catch (error) {
    await session.abortTransaction();
    session.endSession();
    console.error('Error deleting manufacturing batch:', error);
    res.status(500).json({ success: false, message: error.message || 'Server error' });
  }
});

// @desc    Approve a manufacturing batch and update inventory
// @route   POST /api/manufacturing/batch/:id/approve
// @access  Private (Super Admin typically)
router.post('/batch/:id/approve', protect, async (req, res) => {
  const session = await MasterProduct.startSession();
  session.startTransaction();

  try {
    const batchId = req.params.id;
    const batch = await ManufacturingBatch.findById(batchId).session(session);
    
    if (!batch) {
      throw new Error('Batch not found');
    }
    
    if (batch.addedToInventory) {
      throw new Error('Batch has already been added to inventory');
    }

    const masterProduct = await MasterProduct.findById(batch.targetProductId).session(session);
    if (!masterProduct) {
      throw new Error('Target Master Product not found');
    }

    if (batch.status !== 'QC_PASSED') {
      throw new Error('Cannot add to inventory. Batch must pass Quality Control first.');
    }

    // 1. Raw material was deducted upon batch creation.
    // 2. Bulk stock and InventoryLog were already credited to MasterProduct during QC Pass (in qualityControl.js).
    // Here we mark the batch as added to inventory to prevent re-processing.
    batch.addedToInventory = true;
    batch.status = 'INVENTORY ADDED';
    await batch.save({ session });

    await session.commitTransaction();
    session.endSession();

    res.json({ success: true, message: 'Batch approved and inventory updated', batch });
  } catch (error) {
    await session.abortTransaction();
    session.endSession();
    console.error('Error approving manufacturing batch:', error);
    res.status(500).json({ success: false, message: error.message || 'Server error' });
  }
});

// @desc    Validate stock for a manufacturing batch
// @route   POST /api/manufacturing/validate-stock
// @access  Private
router.post('/validate-stock', protect, async (req, res) => {
  try {
    const { productId, batchSize } = req.body;
    
    const recipe = await Recipe.findOne({ productId }).populate('ingredients.rawMaterialId');
    if (!recipe) {
      return res.status(404).json({ success: false, message: 'Recipe not found for this product' });
    }

    const validationResults = [];
    let isStockSufficient = true;

    for (let ingredient of recipe.ingredients) {
      // Calculate required amount for this batch size
      const requiredQty = (ingredient.requiredQuantity / recipe.baseBatchSize) * batchSize;
      const rawMaterial = ingredient.rawMaterialId;
      
      const availableQty = rawMaterial ? rawMaterial.currentStock : 0;
      const isSufficient = availableQty >= requiredQty;
      
      if (!isSufficient) {
        isStockSufficient = false;
      }
      
      validationResults.push({
        rawMaterialId: rawMaterial ? rawMaterial._id : null,
        rawMaterialName: rawMaterial ? rawMaterial.name : 'Unknown',
        requiredQty,
        availableQty,
        isSufficient
      });
    }

    res.json({
      success: true,
      isStockSufficient,
      ingredients: validationResults
    });
  } catch (error) {
    console.error('Error validating stock:', error);
    res.status(500).json({ success: false, message: 'Server error' });
  }
});

module.exports = router;
