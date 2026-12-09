const MasterProduct = require('../models/MasterProduct');
const Product = require('../models/Product');

function deriveMasterName(productName = '', packSize = '') {
  let base = String(productName || '').trim();
  const ps = String(packSize || '').trim();
  if (ps) {
    const escaped = ps.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    base = base.replace(new RegExp(`\\s*${escaped}\\s*$`, 'i'), '').trim();
  }
  base = base
    .replace(/\s*\(?\d+(?:\.\d+)?\s*(?:g|gm|gms|gram|grams|kg|kgs)\)?(?:\s*\([^)]*\))?\s*$/i, '')
    .trim();
  return (base || String(productName || '').trim() || 'UNNAMED PRODUCT').toUpperCase();
}

function slugifyMasterName(name) {
  return String(name || '')
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '');
}

/**
 * Ensures a Product has a valid MasterProduct in MongoDB.
 * Matches by existing ID, exact/prefix name, or creates a new MasterProduct.
 */
async function ensureMasterProductForProduct(productData, masterProductName = '') {
  const existingMasters = await MasterProduct.find({}).lean();
  const currentId = String(productData.masterProductId || '').trim();

  if (currentId && existingMasters.some((m) => String(m._id) === currentId)) {
    return currentId;
  }

  const candidateName = String(masterProductName || '').trim()
    || deriveMasterName(productData.name, productData.packSize);
  const candidateLower = candidateName.toLowerCase();
  const productLower = String(productData.name || '').trim().toLowerCase();

  let matched = existingMasters.find(
    (m) => String(m.name || '').trim().toLowerCase() === candidateLower
  );

  if (!matched) {
    const sorted = [...existingMasters].sort(
      (a, b) => String(b.name || '').length - String(a.name || '').length
    );
    matched = sorted.find((m) => {
      const mLower = String(m.name || '').trim().toLowerCase();
      return mLower && (productLower.startsWith(mLower) || candidateLower.startsWith(mLower));
    });
  }

  if (matched) {
    return String(matched._id);
  }

  const slug = slugifyMasterName(candidateName);
  let newId = currentId || slug || String(Date.now());
  if (existingMasters.some((m) => String(m._id) === newId)) {
    newId = `${newId}_${Date.now()}`;
  }

  await MasterProduct.create({
    _id: newId,
    name: candidateName.toUpperCase(),
    totalStockKg: 0.0,
  });

  return newId;
}

/**
 * Backfills any orphan Products whose masterProductId does not exist in MasterProduct.
 */
async function syncOrphanProductsToMasterProducts() {
  const [masterProducts, products] = await Promise.all([
    MasterProduct.find({}).lean(),
    Product.find({}).lean(),
  ]);

  const masterById = new Map(masterProducts.map((m) => [String(m._id), m]));
  let createdAny = false;

  for (const p of products) {
    const mid = String(p.masterProductId || '').trim();
    if (mid && masterById.has(mid)) continue;

    const resolvedId = await ensureMasterProductForProduct(p);
    if (resolvedId !== mid) {
      await Product.updateOne({ _id: p._id }, { $set: { masterProductId: resolvedId } });
    }
    if (!masterById.has(resolvedId)) {
      const created = await MasterProduct.findById(resolvedId).lean();
      if (created) {
        masterById.set(resolvedId, created);
        createdAny = true;
      }
    }
  }

  if (createdAny) {
    return MasterProduct.find({});
  }
  return null;
}

module.exports = {
  deriveMasterName,
  ensureMasterProductForProduct,
  syncOrphanProductsToMasterProducts,
};
