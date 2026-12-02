const express = require('express');
const router = express.Router();
const { protect, superAdmin } = require('../middleware/auth');
const Sale = require('../models/Sale');
const Product = require('../models/Product');
const Category = require('../models/Category');
const Customer = require('../models/Customer');
const User = require('../models/User');

// Strictly restrict all Super Admin BI Reports to super_admin role
router.use(protect, superAdmin);

const IST_OFFSET_MS = 330 * 60 * 1000;

function toISTDateKey(date) {
  const d = new Date(date);
  return new Date(d.getTime() + IST_OFFSET_MS).toISOString().slice(0, 10);
}

function parseISTDateRange(query, { defaultToday = false } = {}) {
  const nowKey = toISTDateKey(new Date());
  let startKey = query.startDate ? String(query.startDate).slice(0, 10) : (defaultToday ? nowKey : null);
  let endKey = query.endDate ? String(query.endDate).slice(0, 10) : (defaultToday ? nowKey : null);

  if (startKey && !endKey) endKey = startKey;
  if (endKey && !startKey) startKey = endKey;

  if (!startKey || !endKey) return null;

  const start = new Date(`${startKey}T00:00:00.000+05:30`);
  const end = new Date(`${endKey}T23:59:59.999+05:30`);
  if (isNaN(start.getTime()) || isNaN(end.getTime())) return null;

  return { start, end, startKey, endKey };
}

function getPackSizeKg(packSize) {
  if (!packSize) return 0;
  const lower = String(packSize).toLowerCase().trim();
  if (lower.includes('50') && (lower.includes('1kg') || lower.includes('1 kg'))) {
    return 1.0;
  }
  const kgMatch = /([0-9.]+)\s*kg/.exec(lower);
  if (kgMatch) return parseFloat(kgMatch[1]) || 0;
  const gMatch = /([0-9.]+)\s*(?:grams|gram|gm|g)/.exec(lower);
  if (gMatch) return (parseFloat(gMatch[1]) || 0) / 1000.0;
  return 0;
}

function getCollectedAmount(sale) {
  if (sale.status === 'Cancelled') return 0;
  const finalAmt = Number(sale.finalAmount) || 0;
  if (sale.paymentStatus === 'Paid') return finalAmt;
  if (sale.paymentStatus === 'Prepaid') {
    return Math.max(0, Math.min(finalAmt, Number(sale.prepaidAmount) || 0));
  }
  return 0;
}

function getPendingAmount(sale) {
  if (sale.status === 'Cancelled') return 0;
  const finalAmt = Number(sale.finalAmount) || 0;
  return Math.max(0, Number((finalAmt - getCollectedAmount(sale)).toFixed(2)));
}

function round2(n) {
  return Number((Number(n) || 0).toFixed(2));
}

function buildSaleQuery(query, options = {}) {
  const filter = {};
  const range = parseISTDateRange(query, options);
  if (range) {
    filter.dateTime = { $gte: range.start, $lte: range.end };
  }
  if (query.sellerId) filter.sellerId = query.sellerId;
  if (query.customerId) filter.customerId = query.customerId;
  if (query.paymentStatus && query.paymentStatus !== 'All') {
    filter.paymentStatus = query.paymentStatus;
  }
  if (query.deliveryStatus && query.deliveryStatus !== 'All') {
    filter.deliveryStatus = query.deliveryStatus;
  }
  if (query.includeCancelled === 'false') {
    filter.status = { $ne: 'Cancelled' };
  }
  return { filter, range };
}

async function fetchLookupMaps() {
  const [products, categories, customers, users] = await Promise.all([
    Product.find({}).lean(),
    Category.find({}).lean(),
    Customer.find({}).lean(),
    User.find({}, { password: 0 }).lean(),
  ]);

  const productMap = new Map(products.map(p => [String(p._id), p]));
  const categoryMap = new Map(categories.map(c => [String(c._id), c]));
  const customerMap = new Map(customers.map(c => [String(c._id), c]));
  const userMap = new Map(users.map(u => [String(u._id), u]));

  return { productMap, categoryMap, customerMap, userMap };
}

// 1. DAY-END REPORT (EOD Closing Summary)
router.get('/day-end', async (req, res) => {
  try {
    const queryCopy = { ...req.query };
    if (req.query.date && !queryCopy.startDate) {
      queryCopy.startDate = req.query.date;
      queryCopy.endDate = req.query.date;
    }
    const { filter, range } = buildSaleQuery(queryCopy, { defaultToday: true });
    const [sales, lookups] = await Promise.all([
      Sale.find(filter).sort({ dateTime: -1 }).lean(),
      fetchLookupMaps(),
    ]);

    const activeSales = sales.filter(s => s.status !== 'Cancelled');
    const cancelledSales = sales.filter(s => s.status === 'Cancelled');

    let grossSales = 0;
    let totalDiscount = 0;
    let netSales = 0;
    let collectedAmount = 0;
    let pendingAmount = 0;
    let cashTotal = 0;
    let digitalTotal = 0;
    let totalPackets = 0;

    const paymentMap = new Map();
    const deliveryMap = new Map();
    const topProductMap = new Map();
    const topEmployeeMap = new Map();

    for (const s of activeSales) {
      const gross = Number(s.totalAmount) || 0;
      const disc = Number(s.discount) || 0;
      const net = Number(s.finalAmount) || 0;
      const collected = getCollectedAmount(s);
      const pending = getPendingAmount(s);

      grossSales += gross;
      totalDiscount += disc;
      netSales += net;
      collectedAmount += collected;
      pendingAmount += pending;

      const pmLower = String(s.paymentMethod || 'Cash').toLowerCase();
      if (pmLower.includes('upi') || pmLower.includes('gpay') || pmLower.includes('bank') || pmLower.includes('digital')) {
        digitalTotal += collected;
      } else {
        cashTotal += collected;
      }

      // Payment breakdown (by method when collected, else Credit/Pending)
      const methodKey = s.paymentStatus === 'Paid'
        ? (s.paymentMethod || 'Cash')
        : (s.paymentStatus === 'Prepaid' ? `${s.paymentMethod || 'Cash'} (Partial)` : 'Credit / Pending');

      if (!paymentMap.has(methodKey)) {
        paymentMap.set(methodKey, { mode: methodKey, count: 0, billedAmount: 0, collectedAmount: 0, pendingAmount: 0 });
      }
      const pm = paymentMap.get(methodKey);
      pm.count += 1;
      pm.billedAmount = round2(pm.billedAmount + net);
      pm.collectedAmount = round2(pm.collectedAmount + collected);
      pm.pendingAmount = round2(pm.pendingAmount + pending);

      // Delivery breakdown
      const delivKey = s.deliveryStatus || 'Delivered';
      if (!deliveryMap.has(delivKey)) {
        deliveryMap.set(delivKey, { status: delivKey, count: 0, amount: 0 });
      }
      const dm = deliveryMap.get(delivKey);
      dm.count += 1;
      dm.amount = round2(dm.amount + net);

      // Employee breakdown
      const empId = s.sellerId || s.sellerName || 'unassigned';
      const empName = s.sellerName || lookups.userMap.get(empId)?.name || 'Unknown';
      if (!topEmployeeMap.has(empId)) {
        topEmployeeMap.set(empId, { sellerId: empId, sellerName: empName, bills: 0, revenue: 0, collected: 0 });
      }
      const em = topEmployeeMap.get(empId);
      em.bills += 1;
      em.revenue = round2(em.revenue + net);
      em.collected = round2(em.collected + collected);

      for (const item of (s.items || [])) {
        const qty = Number(item.quantity) || 0;
        totalPackets += qty;
        const pid = String(item.productId || item.productName);
        if (!topProductMap.has(pid)) {
          topProductMap.set(pid, {
            productId: pid,
            productName: item.productName,
            packSize: item.packSize,
            quantity: 0,
            revenue: 0,
          });
        }
        const tp = topProductMap.get(pid);
        tp.quantity += qty;
        tp.revenue = round2(tp.revenue + (Number(item.totalAmount) || 0));
      }
    }

    const cancelledAmount = round2(cancelledSales.reduce((acc, s) => acc + (Number(s.finalAmount) || 0), 0));

    res.json({
      success: true,
      summary: {
        dateLabel: range ? (range.startKey === range.endKey ? range.startKey : `${range.startKey} to ${range.endKey}`) : 'Today',
        totalBills: activeSales.length,
        cancelledBills: cancelledSales.length,
        cancelledAmount,
        grossSales: round2(grossSales),
        totalDiscount: round2(totalDiscount),
        netSales: round2(netSales),
        collectedAmount: round2(collectedAmount),
        cashTotal: round2(cashTotal),
        digitalTotal: round2(digitalTotal),
        pendingAmount: round2(pendingAmount),
        totalPackets,
        collectionRate: netSales > 0 ? round2((collectedAmount / netSales) * 100) : 0,
      },
      data: {
        paymentBreakdown: Array.from(paymentMap.values()),
        deliveryBreakdown: Array.from(deliveryMap.values()),
        topProducts: Array.from(topProductMap.values()).sort((a, b) => b.revenue - a.revenue).slice(0, 5),
        topEmployees: Array.from(topEmployeeMap.values()).sort((a, b) => b.revenue - a.revenue),
        recentBills: sales.slice(0, 100).map(s => ({
          id: s._id,
          invoiceNumber: s.invoiceNumber,
          shopName: s.shopName || s.customerName,
          phone: s.phone || lookups.customerMap.get(String(s.customerId || ''))?.mobileNumber || '',
          sellerName: s.sellerName,
          finalAmount: round2(s.finalAmount),
          paymentStatus: s.paymentStatus,
          paymentMethod: s.paymentMethod || 'Cash',
          deliveryStatus: s.deliveryStatus,
          status: s.status || 'Active',
          dateTime: s.dateTime,
        })),
      },
    });
  } catch (error) {
    console.error('Day-End Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate Day-End Report' });
  }
});

// 2. DATEWISE SALES REPORT
router.get('/datewise', async (req, res) => {
  try {
    const { filter, range } = buildSaleQuery(req.query);
    const sales = await Sale.find(filter).sort({ dateTime: 1 }).lean();

    const dayMap = new Map();
    let totalBills = 0;
    let totalPackets = 0;
    let totalGross = 0;
    let totalDiscount = 0;
    let totalNet = 0;
    let totalCollected = 0;
    let totalPending = 0;

    for (const s of sales) {
      const key = toISTDateKey(s.dateTime);
      if (!dayMap.has(key)) {
        dayMap.set(key, {
          date: key,
          billCount: 0,
          cancelledCount: 0,
          packetsSold: 0,
          grossAmount: 0,
          discount: 0,
          netAmount: 0,
          collected: 0,
          pending: 0,
        });
      }
      const row = dayMap.get(key);
      if (s.status === 'Cancelled') {
        row.cancelledCount += 1;
        continue;
      }
      const gross = Number(s.totalAmount) || 0;
      const disc = Number(s.discount) || 0;
      const net = Number(s.finalAmount) || 0;
      const collected = getCollectedAmount(s);
      const pending = getPendingAmount(s);
      const pkts = (s.items || []).reduce((acc, i) => acc + (Number(i.quantity) || 0), 0);

      row.billCount += 1;
      row.packetsSold += pkts;
      row.grossAmount = round2(row.grossAmount + gross);
      row.discount = round2(row.discount + disc);
      row.netAmount = round2(row.netAmount + net);
      row.collected = round2(row.collected + collected);
      row.pending = round2(row.pending + pending);

      totalBills += 1;
      totalPackets += pkts;
      totalGross += gross;
      totalDiscount += disc;
      totalNet += net;
      totalCollected += collected;
      totalPending += pending;
    }

    const rows = Array.from(dayMap.values()).sort((a, b) => b.date.localeCompare(a.date));

    res.json({
      success: true,
      summary: {
        daysCount: rows.length,
        totalBills,
        totalPackets,
        totalGross: round2(totalGross),
        totalDiscount: round2(totalDiscount),
        totalNet: round2(totalNet),
        totalCollected: round2(totalCollected),
        totalPending: round2(totalPending),
        averageDailySales: rows.length > 0 ? round2(totalNet / rows.length) : 0,
      },
      data: rows,
      meta: { range },
    });
  } catch (error) {
    console.error('Datewise Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate Datewise Sales Report' });
  }
});

// 3. BILL WISE SALES REPORT
router.get('/bill-wise', async (req, res) => {
  try {
    const { filter } = buildSaleQuery(req.query);
    const search = req.query.search ? String(req.query.search).trim().toLowerCase() : '';
    const [rawSales, lookups] = await Promise.all([
      Sale.find(filter).sort({ dateTime: -1 }).lean(),
      fetchLookupMaps(),
    ]);
    let sales = rawSales;

    if (search) {
      sales = sales.filter(s =>
        (s.invoiceNumber || '').toLowerCase().includes(search) ||
        (s.shopName || '').toLowerCase().includes(search) ||
        (s.customerName || '').toLowerCase().includes(search) ||
        (s.sellerName || '').toLowerCase().includes(search)
      );
    }

    const active = sales.filter(s => s.status !== 'Cancelled');
    const summary = {
      totalBills: sales.length,
      activeBills: active.length,
      cancelledBills: sales.length - active.length,
      grossTotal: round2(active.reduce((a, s) => a + (Number(s.totalAmount) || 0), 0)),
      discountTotal: round2(active.reduce((a, s) => a + (Number(s.discount) || 0), 0)),
      netTotal: round2(active.reduce((a, s) => a + (Number(s.finalAmount) || 0), 0)),
      collectedTotal: round2(active.reduce((a, s) => a + getCollectedAmount(s), 0)),
      pendingTotal: round2(active.reduce((a, s) => a + getPendingAmount(s), 0)),
    };

    const data = sales.map(s => ({
      id: s._id,
      invoiceNumber: s.invoiceNumber,
      customerId: s.customerId,
      customerName: s.customerName,
      shopName: s.shopName,
      phone: s.phone || lookups.customerMap.get(String(s.customerId || ''))?.mobileNumber || '',
      sellerId: s.sellerId,
      sellerName: s.sellerName,
      sellerRole: s.sellerRole,
      itemCount: (s.items || []).length,
      packetCount: (s.items || []).reduce((a, i) => a + (Number(i.quantity) || 0), 0),
      totalAmount: round2(s.totalAmount),
      discount: round2(s.discount),
      finalAmount: round2(s.finalAmount),
      collectedAmount: round2(getCollectedAmount(s)),
      pendingAmount: round2(getPendingAmount(s)),
      paymentStatus: s.paymentStatus,
      paymentMethod: s.paymentMethod || 'Cash',
      prepaidAmount: round2(s.prepaidAmount),
      deliveryStatus: s.deliveryStatus,
      status: s.status || 'Active',
      cancelReason: s.cancelReason,
      dateTime: s.dateTime,
      items: s.items || [],
    }));

    res.json({ success: true, summary, data });
  } catch (error) {
    console.error('Bill Wise Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate Bill Wise Sales Report' });
  }
});

// 4. CUSTOMERWISE SALES REPORT
router.get('/customer-wise', async (req, res) => {
  try {
    const { filter } = buildSaleQuery({ ...req.query, includeCancelled: 'false' });
    const [sales, lookups] = await Promise.all([
      Sale.find(filter).sort({ dateTime: -1 }).lean(),
      fetchLookupMaps(),
    ]);

    const custMap = new Map();
    for (const s of sales) {
      const cid = String(s.customerId || s.shopName || 'unknown');
      const cust = lookups.customerMap.get(cid);
      if (!custMap.has(cid)) {
        custMap.set(cid, {
          customerId: cid,
          customerName: s.customerName || cust?.name || 'Unknown',
          shopName: s.shopName || cust?.shopName || s.customerName || 'Shop',
          city: cust?.city || '',
          district: cust?.district || '',
          phone: s.phone || cust?.mobileNumber || '',
          gstNumber: cust?.gstNumber || '',
          orderCount: 0,
          packetsBought: 0,
          grossSpend: 0,
          discount: 0,
          totalSpend: 0,
          collected: 0,
          outstanding: 0,
          lastPurchaseDate: s.dateTime,
        });
      }
      const row = custMap.get(cid);
      const net = Number(s.finalAmount) || 0;
      row.orderCount += 1;
      row.packetsBought += (s.items || []).reduce((a, i) => a + (Number(i.quantity) || 0), 0);
      row.grossSpend = round2(row.grossSpend + (Number(s.totalAmount) || 0));
      row.discount = round2(row.discount + (Number(s.discount) || 0));
      row.totalSpend = round2(row.totalSpend + net);
      row.collected = round2(row.collected + getCollectedAmount(s));
      row.outstanding = round2(row.outstanding + getPendingAmount(s));
      if (new Date(s.dateTime) > new Date(row.lastPurchaseDate)) {
        row.lastPurchaseDate = s.dateTime;
      }
    }

    const rows = Array.from(custMap.values())
      .map(r => ({ ...r, avgOrderValue: r.orderCount > 0 ? round2(r.totalSpend / r.orderCount) : 0 }))
      .sort((a, b) => b.totalSpend - a.totalSpend);

    const totalSpendAll = rows.reduce((a, r) => a + r.totalSpend, 0);
    const totalOutstanding = rows.reduce((a, r) => a + r.outstanding, 0);

    res.json({
      success: true,
      summary: {
        activeCustomers: rows.length,
        totalOrders: rows.reduce((a, r) => a + r.orderCount, 0),
        totalSpend: round2(totalSpendAll),
        totalCollected: round2(rows.reduce((a, r) => a + r.collected, 0)),
        totalOutstanding: round2(totalOutstanding),
      },
      data: rows,
    });
  } catch (error) {
    console.error('Customerwise Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate Customerwise Sales Report' });
  }
});

// 5. PRODUCTWISE SALES REPORT
router.get('/product-wise', async (req, res) => {
  try {
    const { filter } = buildSaleQuery({ ...req.query, includeCancelled: 'false' });
    const [sales, lookups] = await Promise.all([
      Sale.find(filter).lean(),
      fetchLookupMaps(),
    ]);

    const prodAgg = new Map();
    let totalRevenue = 0;
    let totalPackets = 0;
    let totalWeightKg = 0;

    for (const s of sales) {
      const saleGross = Number(s.totalAmount) || 0;
      const saleDiscount = Number(s.discount) || 0;

      for (const item of (s.items || [])) {
        const pid = String(item.productId || `${item.productName}_${item.packSize}`);
        const productDoc = lookups.productMap.get(pid);
        const qty = Number(item.quantity) || 0;
        const itemTotal = Number(item.totalAmount) || 0;
        // Pro-rata net revenue after bill discount
        const proRataDiscount = saleGross > 0 ? (itemTotal / saleGross) * saleDiscount : 0;
        const netItemRev = Math.max(0, itemTotal - proRataDiscount);
        const weightKg = qty * getPackSizeKg(item.packSize || productDoc?.packSize);

        if (!prodAgg.has(pid)) {
          const catDoc = productDoc?.categoryId ? lookups.categoryMap.get(String(productDoc.categoryId)) : null;
          prodAgg.set(pid, {
            productId: pid,
            productName: item.productName || productDoc?.name || 'Product',
            packSize: item.packSize || productDoc?.packSize || '',
            categoryName: catDoc?.name || 'Uncategorized',
            packetsSold: 0,
            weightKg: 0,
            grossRevenue: 0,
            netRevenue: 0,
            remainingStock: productDoc ? Number(productDoc.remainingStock) || 0 : 0,
            orderCount: 0,
          });
        }
        const entry = prodAgg.get(pid);
        entry.packetsSold += qty;
        entry.weightKg = Number((entry.weightKg + weightKg).toFixed(3));
        entry.grossRevenue = round2(entry.grossRevenue + itemTotal);
        entry.netRevenue = round2(entry.netRevenue + netItemRev);
        entry.orderCount += 1;

        totalRevenue += netItemRev;
        totalPackets += qty;
        totalWeightKg += weightKg;
      }
    }

    const rows = Array.from(prodAgg.values())
      .map(r => ({
        ...r,
        productCode: r.productId.length > 6 ? r.productId.slice(-6).toUpperCase() : r.productId.toUpperCase(),
        billCount: r.orderCount,
        avgRate: r.packetsSold > 0 ? round2(r.grossRevenue / r.packetsSold) : 0,
        sharePercent: totalRevenue > 0 ? round2((r.netRevenue / totalRevenue) * 100) : 0,
      }))
      .sort((a, b) => b.netRevenue - a.netRevenue);

    res.json({
      success: true,
      summary: {
        skuCount: rows.length,
        totalPackets,
        totalWeightKg: round2(totalWeightKg),
        totalRevenue: round2(totalRevenue),
      },
      data: rows,
    });
  } catch (error) {
    console.error('Productwise Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate Productwise Sales Report' });
  }
});

// 6. CATEGORYWISE SALES REPORT
router.get('/category-wise', async (req, res) => {
  try {
    const { filter } = buildSaleQuery({ ...req.query, includeCancelled: 'false' });
    const [sales, lookups] = await Promise.all([
      Sale.find(filter).lean(),
      fetchLookupMaps(),
    ]);

    const catAgg = new Map();
    let totalRevenue = 0;
    let totalPackets = 0;
    let totalWeightKg = 0;

    for (const s of sales) {
      const saleGross = Number(s.totalAmount) || 0;
      const saleDiscount = Number(s.discount) || 0;

      for (const item of (s.items || [])) {
        const pid = String(item.productId || '');
        const productDoc = lookups.productMap.get(pid);
        const catId = productDoc?.categoryId ? String(productDoc.categoryId) : 'uncategorized';
        const catDoc = lookups.categoryMap.get(catId);
        const catName = catDoc?.name || 'Uncategorized';

        const qty = Number(item.quantity) || 0;
        const itemTotal = Number(item.totalAmount) || 0;
        const proRataDiscount = saleGross > 0 ? (itemTotal / saleGross) * saleDiscount : 0;
        const netRev = Math.max(0, itemTotal - proRataDiscount);
        const weightKg = qty * getPackSizeKg(item.packSize || productDoc?.packSize);

        if (!catAgg.has(catId)) {
          catAgg.set(catId, {
            categoryId: catId,
            categoryName: catName,
            skuSet: new Set(),
            billSet: new Set(),
            packetsSold: 0,
            weightKg: 0,
            grossRevenue: 0,
            netRevenue: 0,
          });
        }
        const row = catAgg.get(catId);
        row.skuSet.add(pid || item.productName);
        row.billSet.add(String(s._id));
        row.packetsSold += qty;
        row.weightKg = Number((row.weightKg + weightKg).toFixed(3));
        row.grossRevenue = round2(row.grossRevenue + itemTotal);
        row.netRevenue = round2(row.netRevenue + netRev);

        totalRevenue += netRev;
        totalPackets += qty;
        totalWeightKg += weightKg;
      }
    }

    const rows = Array.from(catAgg.values())
      .map(r => ({
        categoryId: r.categoryId,
        categoryName: r.categoryName,
        skuCount: r.skuSet.size,
        billCount: r.billSet.size,
        packetsSold: r.packetsSold,
        weightKg: round2(r.weightKg),
        grossRevenue: r.grossRevenue,
        netRevenue: r.netRevenue,
        sharePercent: totalRevenue > 0 ? round2((r.netRevenue / totalRevenue) * 100) : 0,
      }))
      .sort((a, b) => b.netRevenue - a.netRevenue);

    res.json({
      success: true,
      summary: {
        categoryCount: rows.length,
        totalPackets,
        totalWeightKg: round2(totalWeightKg),
        totalRevenue: round2(totalRevenue),
      },
      data: rows,
    });
  } catch (error) {
    console.error('Categorywise Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate Categorywise Sales Report' });
  }
});

// 7. EMPLOYEEWISE SALES REPORT
router.get('/employee-wise', async (req, res) => {
  try {
    const { filter } = buildSaleQuery(req.query);
    const [sales, lookups] = await Promise.all([
      Sale.find(filter).lean(),
      fetchLookupMaps(),
    ]);

    const empMap = new Map();
    for (const s of sales) {
      const empId = String(s.sellerId || s.sellerName || 'unassigned');
      const userDoc = lookups.userMap.get(empId);
      if (!empMap.has(empId)) {
        empMap.set(empId, {
          sellerId: empId,
          employeeCode: empId.length > 6 ? empId.slice(-6).toUpperCase() : empId.toUpperCase(),
          sellerName: s.sellerName || userDoc?.name || 'Unknown Seller',
          phoneNumber: userDoc?.phoneNumber || '',
          sellerRole: s.sellerRole || userDoc?.role || 'seller',
          billCount: 0,
          packetsSold: 0,
          cancelledCount: 0,
          shopsSet: new Set(),
          grossSales: 0,
          discountGiven: 0,
          netRevenue: 0,
          collected: 0,
          pending: 0,
          pendingDeliveries: 0,
        });
      }
      const row = empMap.get(empId);
      if (s.status === 'Cancelled') {
        row.cancelledCount += 1;
        continue;
      }
      row.billCount += 1;
      row.packetsSold += (s.items || []).reduce((a, i) => a + (Number(i.quantity) || 0), 0);
      if (s.customerId || s.shopName) row.shopsSet.add(String(s.customerId || s.shopName));
      row.grossSales = round2(row.grossSales + (Number(s.totalAmount) || 0));
      row.discountGiven = round2(row.discountGiven + (Number(s.discount) || 0));
      row.netRevenue = round2(row.netRevenue + (Number(s.finalAmount) || 0));
      row.collected = round2(row.collected + getCollectedAmount(s));
      row.pending = round2(row.pending + getPendingAmount(s));
      if (s.deliveryStatus !== 'Delivered') {
        row.pendingDeliveries += 1;
      }
    }

    const rows = Array.from(empMap.values())
      .map(r => ({
        sellerId: r.sellerId,
        employeeCode: r.employeeCode,
        sellerName: r.sellerName,
        phoneNumber: r.phoneNumber,
        sellerRole: r.sellerRole,
        billCount: r.billCount,
        packetsSold: r.packetsSold,
        cancelledCount: r.cancelledCount,
        shopsCovered: r.shopsSet.size,
        grossSales: r.grossSales,
        discountGiven: r.discountGiven,
        netRevenue: r.netRevenue,
        collected: r.collected,
        pending: r.pending,
        collectionRate: r.netRevenue > 0 ? round2((r.collected / r.netRevenue) * 100) : 0,
        avgOrderValue: r.billCount > 0 ? round2(r.netRevenue / r.billCount) : 0,
        pendingDeliveries: r.pendingDeliveries,
      }))
      .sort((a, b) => b.netRevenue - a.netRevenue);

    const totalRevenue = rows.reduce((a, r) => a + r.netRevenue, 0);
    const totalCollected = rows.reduce((a, r) => a + r.collected, 0);

    res.json({
      success: true,
      summary: {
        employeeCount: rows.length,
        totalBills: rows.reduce((a, r) => a + r.billCount, 0),
        totalRevenue: round2(totalRevenue),
        totalCollected: round2(totalCollected),
        totalPending: round2(rows.reduce((a, r) => a + r.pending, 0)),
        overallCollectionRate: totalRevenue > 0 ? round2((totalCollected / totalRevenue) * 100) : 0,
      },
      data: rows,
    });
  } catch (error) {
    console.error('Employeewise Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate Employeewise Sales Report' });
  }
});

// 8. SALES ORDER REPORT (Fulfillment & Delivery Pipeline + Employee Summary)
router.get('/sales-orders', async (req, res) => {
  try {
    const { filter } = buildSaleQuery(req.query);
    const [sales, lookups] = await Promise.all([
      Sale.find(filter).sort({ dateTime: -1 }).lean(),
      fetchLookupMaps(),
    ]);

    let deliveredCount = 0;
    let pendingDeliveryCount = 0;
    let outForDeliveryCount = 0;
    let cancelledCount = 0;
    let pendingDeliveryValue = 0;
    let totalOrderAmount = 0;
    const now = Date.now();
    const empSummaryMap = new Map();

    const orders = sales.map(s => {
      const isCancelled = s.status === 'Cancelled';
      const deliv = s.deliveryStatus || 'Delivered';
      const finalAmt = Number(s.finalAmount) || 0;
      const empId = String(s.sellerId || s.sellerName || 'unassigned');
      const empName = s.sellerName || lookups.userMap.get(empId)?.name || 'Unknown';

      if (!empSummaryMap.has(empId)) {
        empSummaryMap.set(empId, {
          sellerId: empId,
          sellerName: empName,
          totalOrders: 0,
          deliveredCount: 0,
          pendingCount: 0,
          outForDeliveryCount: 0,
          cancelledCount: 0,
          totalAmount: 0,
          gstAmount: 0,
        });
      }
      const es = empSummaryMap.get(empId);
      es.totalOrders += 1;

      if (isCancelled) {
        cancelledCount += 1;
        es.cancelledCount += 1;
      } else {
        totalOrderAmount += finalAmt;
        es.totalAmount = round2(es.totalAmount + finalAmt);
        // Inclusive 5% GST estimate unless product gstRate differs
        let orderGst = 0;
        for (const item of (s.items || [])) {
          const pDoc = lookups.productMap.get(String(item.productId || ''));
          const gstRate = pDoc && pDoc.gstRate != null ? Number(pDoc.gstRate) : 5.0;
          const itemAmt = Number(item.totalAmount) || 0;
          const taxable = gstRate > 0 ? itemAmt / (1 + gstRate / 100.0) : itemAmt;
          orderGst += (itemAmt - taxable);
        }
        es.gstAmount = round2(es.gstAmount + orderGst);

        if (deliv === 'Delivered') {
          deliveredCount += 1;
          es.deliveredCount += 1;
        } else if (deliv === 'Out for Delivery') {
          outForDeliveryCount += 1;
          es.outForDeliveryCount += 1;
          pendingDeliveryValue += finalAmt;
        } else {
          pendingDeliveryCount += 1;
          es.pendingCount += 1;
          pendingDeliveryValue += finalAmt;
        }
      }

      const ageDays = Math.max(0, Math.floor((now - new Date(s.dateTime).getTime()) / (24 * 60 * 60 * 1000)));
      return {
        id: s._id,
        invoiceNumber: s.invoiceNumber,
        shopName: s.shopName || s.customerName,
        customerName: s.customerName,
        phone: s.phone || lookups.customerMap.get(String(s.customerId || ''))?.mobileNumber || '',
        sellerName: empName,
        itemCount: (s.items || []).length,
        packetCount: (s.items || []).reduce((a, i) => a + (Number(i.quantity) || 0), 0),
        finalAmount: round2(finalAmt),
        paymentStatus: s.paymentStatus,
        deliveryStatus: deliv,
        status: s.status || 'Active',
        cancelReason: s.cancelReason,
        ageDays,
        dateTime: s.dateTime,
      };
    });

    const employeeSummary = Array.from(empSummaryMap.values())
      .map(e => {
        const activeOrders = e.totalOrders - e.cancelledCount;
        return {
          ...e,
          avgOrderValue: activeOrders > 0 ? round2(e.totalAmount / activeOrders) : 0,
        };
      })
      .sort((a, b) => b.totalAmount - a.totalAmount);

    res.json({
      success: true,
      summary: {
        employeeCount: employeeSummary.length,
        totalOrders: orders.length,
        deliveredCount,
        pendingDeliveryCount,
        outForDeliveryCount,
        cancelledCount,
        totalOrderAmount: round2(totalOrderAmount),
        pendingDeliveryValue: round2(pendingDeliveryValue),
      },
      employeeSummary,
      data: orders,
    });
  } catch (error) {
    console.error('Sales Order Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate Sales Order Report' });
  }
});

// 9. PROFIT REPORT
router.get('/profit', async (req, res) => {
  try {
    const { filter } = buildSaleQuery({ ...req.query, includeCancelled: 'false' });
    const [sales, lookups] = await Promise.all([
      Sale.find(filter).lean(),
      fetchLookupMaps(),
    ]);

    let grossRevenue = 0;
    let totalDiscount = 0;
    let netRevenue = 0;
    let totalCogs = 0;
    let missingCostCount = 0;

    const prodMap = new Map();
    const catMap = new Map();
    const empMap = new Map();

    for (const s of sales) {
      const sGross = Number(s.totalAmount) || 0;
      const sDisc = Number(s.discount) || 0;
      const sNet = Number(s.finalAmount) || 0;
      grossRevenue += sGross;
      totalDiscount += sDisc;
      netRevenue += sNet;

      const empId = String(s.sellerId || s.sellerName || 'unassigned');
      if (!empMap.has(empId)) {
        empMap.set(empId, { sellerId: empId, sellerName: s.sellerName || 'Unknown', revenue: 0, cogs: 0, profit: 0, bills: 0 });
      }
      const empRow = empMap.get(empId);
      empRow.bills += 1;
      empRow.revenue = round2(empRow.revenue + sNet);

      for (const item of (s.items || [])) {
        const pid = String(item.productId || item.productName);
        const productDoc = lookups.productMap.get(pid);
        const qty = Number(item.quantity) || 0;
        const itemGross = Number(item.totalAmount) || 0;
        const proRataDisc = sGross > 0 ? (itemGross / sGross) * sDisc : 0;
        const itemNetRev = Math.max(0, itemGross - proRataDisc);
        const unitCost = productDoc ? (Number(productDoc.costPrice) || 0) : 0;
        if (unitCost <= 0) missingCostCount += 1;
        const itemCogs = unitCost * qty;
        const itemProfit = itemNetRev - itemCogs;

        totalCogs += itemCogs;
        empRow.cogs = round2(empRow.cogs + itemCogs);
        empRow.profit = round2(empRow.profit + itemProfit);

        const catId = productDoc?.categoryId ? String(productDoc.categoryId) : 'uncategorized';
        const catName = lookups.categoryMap.get(catId)?.name || 'Uncategorized';

        if (!prodMap.has(pid)) {
          prodMap.set(pid, {
            productId: pid,
            productName: item.productName || productDoc?.name || 'Product',
            packSize: item.packSize || productDoc?.packSize || '',
            categoryName: catName,
            unitsSold: 0,
            unitCost,
            revenue: 0,
            cogs: 0,
            profit: 0,
          });
        }
        const pr = prodMap.get(pid);
        pr.unitsSold += qty;
        pr.revenue = round2(pr.revenue + itemNetRev);
        pr.cogs = round2(pr.cogs + itemCogs);
        pr.profit = round2(pr.profit + itemProfit);

        if (!catMap.has(catId)) {
          catMap.set(catId, { categoryId: catId, categoryName: catName, revenue: 0, cogs: 0, profit: 0 });
        }
        const cr = catMap.get(catId);
        cr.revenue = round2(cr.revenue + itemNetRev);
        cr.cogs = round2(cr.cogs + itemCogs);
        cr.profit = round2(cr.profit + itemProfit);
      }
    }

    const grossProfit = netRevenue - totalCogs;
    const marginPercent = netRevenue > 0 ? (grossProfit / netRevenue) * 100 : 0;

    const addMargin = (r) => ({
      ...r,
      marginPercent: r.revenue > 0 ? round2((r.profit / r.revenue) * 100) : 0,
    });

    const byProduct = Array.from(prodMap.values()).map(addMargin).sort((a, b) => b.profit - a.profit);
    const byCategory = Array.from(catMap.values()).map(addMargin).sort((a, b) => b.profit - a.profit);
    const byEmployee = Array.from(empMap.values()).map(addMargin).sort((a, b) => b.profit - a.profit);
    const lowMarginCount = byProduct.filter(p => p.marginPercent < 10).length;

    res.json({
      success: true,
      summary: {
        grossRevenue: round2(grossRevenue),
        totalDiscount: round2(totalDiscount),
        netRevenue: round2(netRevenue),
        totalCogs: round2(totalCogs),
        grossProfit: round2(grossProfit),
        marginPercent: round2(marginPercent),
        lowMarginSkuCount: lowMarginCount,
        missingCostEntries: missingCostCount,
      },
      data: {
        byProduct,
        byCategory,
        byEmployee,
      },
    });
  } catch (error) {
    console.error('Profit Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate Profit Report' });
  }
});

// 10. GST REPORT (GSTR-1 Ready Summary, Inclusive Tax Basis)
router.get('/gst', async (req, res) => {
  try {
    const { filter } = buildSaleQuery({ ...req.query, includeCancelled: 'false' });
    const [sales, lookups] = await Promise.all([
      Sale.find(filter).sort({ dateTime: -1 }).lean(),
      fetchLookupMaps(),
    ]);

    let totalInvoiceValue = 0;
    let totalTaxableValue = 0;
    let totalCgst = 0;
    let totalSgst = 0;
    let totalGst = 0;
    let b2bInvoices = 0;
    let b2cInvoices = 0;

    const rateMap = new Map();
    const invoices = [];

    for (const s of sales) {
      const sGross = Number(s.totalAmount) || 0;
      const sDisc = Number(s.discount) || 0;
      const cust = lookups.customerMap.get(String(s.customerId || ''));
      const gstNumber = (cust?.gstNumber || '').trim();
      const isB2B = gstNumber.length >= 10;
      if (isB2B) b2bInvoices += 1;
      else b2cInvoices += 1;

      let invTaxable = 0;
      let invGst = 0;
      let invTotal = 0;

      for (const item of (s.items || [])) {
        const pid = String(item.productId || '');
        const productDoc = lookups.productMap.get(pid);
        const gstRate = productDoc && productDoc.gstRate != null ? Number(productDoc.gstRate) : 5.0;
        const hsnCode = (productDoc?.hsnCode || '0910').trim();

        const itemGross = Number(item.totalAmount) || 0;
        const proRataDisc = sGross > 0 ? (itemGross / sGross) * sDisc : 0;
        const itemNetTotal = Math.max(0, itemGross - proRataDisc);

        const taxable = gstRate > 0 ? itemNetTotal / (1 + gstRate / 100.0) : itemNetTotal;
        const gstAmt = itemNetTotal - taxable;
        const cgst = gstAmt / 2.0;
        const sgst = gstAmt / 2.0;

        invTaxable += taxable;
        invGst += gstAmt;
        invTotal += itemNetTotal;

        const rateKey = `${hsnCode}_${gstRate}`;
        if (!rateMap.has(rateKey)) {
          rateMap.set(rateKey, {
            hsnCode,
            gstRate,
            taxableValue: 0,
            cgst: 0,
            sgst: 0,
            totalGst: 0,
            invoiceTotal: 0,
          });
        }
        const rm = rateMap.get(rateKey);
        rm.taxableValue = round2(rm.taxableValue + taxable);
        rm.cgst = round2(rm.cgst + cgst);
        rm.sgst = round2(rm.sgst + sgst);
        rm.totalGst = round2(rm.totalGst + gstAmt);
        rm.invoiceTotal = round2(rm.invoiceTotal + itemNetTotal);
      }

      const invCgst = invGst / 2.0;
      const invSgst = invGst / 2.0;

      totalInvoiceValue += invTotal;
      totalTaxableValue += invTaxable;
      totalCgst += invCgst;
      totalSgst += invSgst;
      totalGst += invGst;

      invoices.push({
        id: s._id,
        invoiceNumber: s.invoiceNumber,
        dateTime: s.dateTime,
        shopName: s.shopName || s.customerName,
        gstNumber: gstNumber || 'Unregistered (B2C)',
        isB2B,
        taxableValue: round2(invTaxable),
        cgst: round2(invCgst),
        sgst: round2(invSgst),
        totalGst: round2(invGst),
        invoiceTotal: round2(invTotal),
      });
    }

    res.json({
      success: true,
      summary: {
        basis: 'Tax Inclusive (Standard Spices GST)',
        invoiceCount: invoices.length,
        b2bInvoices,
        b2cInvoices,
        taxableValue: round2(totalTaxableValue),
        cgst: round2(totalCgst),
        sgst: round2(totalSgst),
        totalGst: round2(totalGst),
        invoiceTotal: round2(totalInvoiceValue),
      },
      data: {
        hsnSummary: Array.from(rateMap.values()).sort((a, b) => b.invoiceTotal - a.invoiceTotal),
        invoices,
      },
    });
  } catch (error) {
    console.error('GST Report error:', error);
    res.status(500).json({ success: false, message: 'Failed to generate GST Report' });
  }
});

module.exports = router;
