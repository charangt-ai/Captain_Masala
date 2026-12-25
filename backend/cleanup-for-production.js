/**
 * Production Data Cleanup Script for Captain Masala
 *
 * Default mode is DRY RUN (prints counts without deleting anything).
 *
 * Usage:
 *   set MONGODB_URI=mongodb+srv://...   (PowerShell: $env:MONGODB_URI="...")
 *   node backend/cleanup-for-production.js                  # Dry run (preview counts)
 *   node backend/cleanup-for-production.js --confirm        # Option A: Wipe orders/customers/batches, reset stock to 0, keep catalog & SUPER_ADMIN
 *   node backend/cleanup-for-production.js --confirm --keep-all-users   # Same as above, also keep existing seller/staff accounts
 *   node backend/cleanup-for-production.js --confirm --wipe-catalog     # Option B: Wipe everything except SUPER_ADMIN
 */

const mongoose = require('mongoose');
const dotenv = require('dotenv');
const path = require('path');

dotenv.config({ path: path.join(__dirname, '.env') });

const Sale = require('./models/Sale');
const Customer = require('./models/Customer');
const InventoryLog = require('./models/InventoryLog');
const ManufacturingBatch = require('./models/ManufacturingBatch');
const ProductionPlan = require('./models/ProductionPlan');
const MaterialIssue = require('./models/MaterialIssue');
const QualityControl = require('./models/QualityControl');
const FinishedGoodsBatch = require('./models/FinishedGoodsBatch');
const BatchCosting = require('./models/BatchCosting');
const PackagingAllocation = require('./models/PackagingAllocation');
const SemiFinishedGoods = require('./models/SemiFinishedGoods');
const StockAdjustment = require('./models/StockAdjustment');
const StockAlert = require('./models/StockAlert');
const DailyStockValuation = require('./models/DailyStockValuation');

const Category = require('./models/Category');
const MasterProduct = require('./models/MasterProduct');
const Product = require('./models/Product');
const RawMaterial = require('./models/RawMaterial');
const PackagingMaterial = require('./models/PackagingMaterial');
const Recipe = require('./models/Recipe');
const User = require('./models/User');

const args = new Set(process.argv.slice(2));
const isConfirm = args.has('--confirm');
const keepAllUsers = args.has('--keep-all-users');
const wipeCatalog = args.has('--wipe-catalog');

const TRANSACTIONAL_MODELS = [
  ['Sale (Orders / Bills)', Sale],
  ['Customer', Customer],
  ['InventoryLog', InventoryLog],
  ['ManufacturingBatch', ManufacturingBatch],
  ['ProductionPlan', ProductionPlan],
  ['MaterialIssue', MaterialIssue],
  ['QualityControl', QualityControl],
  ['FinishedGoodsBatch', FinishedGoodsBatch],
  ['BatchCosting', BatchCosting],
  ['PackagingAllocation', PackagingAllocation],
  ['SemiFinishedGoods', SemiFinishedGoods],
  ['StockAdjustment', StockAdjustment],
  ['StockAlert', StockAlert],
  ['DailyStockValuation', DailyStockValuation],
];

const CATALOG_MODELS = [
  ['Category', Category],
  ['MasterProduct', MasterProduct],
  ['Product', Product],
  ['RawMaterial', RawMaterial],
  ['PackagingMaterial', PackagingMaterial],
  ['Recipe', Recipe],
];

async function run() {
  const uri = process.env.MONGODB_URI;
  if (!uri) {
    console.error('ERROR: MONGODB_URI environment variable is not set.');
    console.error('Set it first, e.g. in PowerShell: $env:MONGODB_URI="mongodb+srv://..."');
    process.exit(1);
  }

  await mongoose.connect(uri);
  console.log(`Connected to MongoDB: ${mongoose.connection.host}`);
  console.log(`Mode: ${isConfirm ? (wipeCatalog ? 'EXECUTE (Option B - Full Wipe)' : 'EXECUTE (Option A - Clean Slate, Keep Catalog)') : 'DRY RUN (no changes will be made)'}\n`);

  console.log('--- Transactional / Dummy Collections (will be wiped) ---');
  for (const [label, Model] of TRANSACTIONAL_MODELS) {
    const count = await Model.countDocuments();
    console.log(`  ${label}: ${count}`);
  }

  console.log('\n--- Catalog & Master Collections ---');
  for (const [label, Model] of CATALOG_MODELS) {
    const count = await Model.countDocuments();
    console.log(`  ${label}: ${count} (${wipeCatalog ? 'will be wiped' : 'will be kept, stock reset to 0'})`);
  }

  const allUsers = await User.find({}, 'name username email role').lean();
  const superAdmins = allUsers.filter((u) => String(u.role || '').toUpperCase() === 'SUPER_ADMIN');
  const otherUsers = allUsers.filter((u) => String(u.role || '').toUpperCase() !== 'SUPER_ADMIN');
  console.log('\n--- Users ---');
  console.log(`  SUPER_ADMIN (kept): ${superAdmins.length} -> ${superAdmins.map((u) => u.email || u.username).join(', ') || 'NONE!'}`);
  console.log(`  Other users (${keepAllUsers ? 'kept' : 'will be removed'}): ${otherUsers.length}`);

  if (superAdmins.length === 0) {
    console.error('\nABORTING: No SUPER_ADMIN user found. Refusing to run to avoid locking you out.');
    await mongoose.disconnect();
    process.exit(1);
  }

  if (!isConfirm) {
    console.log('\nDry run complete. Re-run with --confirm to execute.');
    await mongoose.disconnect();
    return;
  }

  console.log('\nExecuting cleanup...');
  for (const [label, Model] of TRANSACTIONAL_MODELS) {
    const res = await Model.deleteMany({});
    console.log(`  Deleted ${res.deletedCount} from ${label}`);
  }

  if (wipeCatalog) {
    for (const [label, Model] of CATALOG_MODELS) {
      const res = await Model.deleteMany({});
      console.log(`  Deleted ${res.deletedCount} from ${label}`);
    }
  } else {
    const [pRes, mRes, rRes, pkRes] = await Promise.all([
      Product.updateMany({}, { $set: { remainingStock: 0 } }),
      MasterProduct.updateMany({}, { $set: { totalStockKg: 0 } }),
      RawMaterial.updateMany({}, { $set: { currentStock: 0 } }),
      PackagingMaterial.updateMany({}, { $set: { currentStock: 0 } }),
    ]);
    console.log(`  Reset stock to 0: Products(${pRes.modifiedCount}), MasterProducts(${mRes.modifiedCount}), RawMaterials(${rRes.modifiedCount}), Packaging(${pkRes.modifiedCount})`);
  }

  if (!keepAllUsers) {
    const uRes = await User.deleteMany({ role: { $not: /^super_admin$/i } });
    console.log(`  Removed ${uRes.deletedCount} non-SUPER_ADMIN user(s)`);
  }

  console.log('\nCleanup complete!');
  await mongoose.disconnect();
}

run().catch(async (err) => {
  console.error('Cleanup failed:', err);
  try { await mongoose.disconnect(); } catch (_) {}
  process.exit(1);
});
