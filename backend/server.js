const express = require('express');
const cors = require('cors');
const dotenv = require('dotenv');
const connectDB = require('./config/db');

// Load env vars
dotenv.config();

// Connect to database
connectDB();

const app = express();

// Middleware
app.use(cors());
app.use(express.json({ limit: '50mb' })); // For base64 images

// Route files
const authRoutes = require('./routes/auth');
const userRoutes = require('./routes/users');
const productRoutes = require('./routes/products');
const masterProductRoutes = require('./routes/masterProducts');
const categoryRoutes = require('./routes/categories');
const customerRoutes = require('./routes/customers');
const saleRoutes = require('./routes/sales');
const inventoryRoutes = require('./routes/inventory');
const manufacturingRoutes = require('./routes/manufacturing');
const rawMaterialRoutes = require('./routes/rawMaterials');
const recipeRoutes = require('./routes/recipes');
const productionPlanRoutes = require('./routes/productionPlans');
const materialIssueRoutes = require('./routes/materialIssues');
const qualityControlRoutes = require('./routes/qualityControl');
const finishedGoodsRoutes = require('./routes/finishedGoods');
const batchCostingRoutes = require('./routes/batchCosting');
const { protect } = require('./middleware/auth');
const reportsRoutes = require('./routes/reports');
const backupRoutes = require('./routes/backup');
const { setupCronJobs } = require('./cron/scheduler');

// Real-time SSE sync clients
const syncClients = new Set();
function broadcastSync(entity) {
  const payload = `data: ${JSON.stringify({ entity, ts: Date.now() })}\n\n`;
  for (const client of syncClients) {
    try {
      client.write(payload);
    } catch (_) {
      syncClients.delete(client);
    }
  }
}

// Broadcast successful mutations to all connected Mobile & Web clients
app.use('/api', (req, res, next) => {
  if (['POST', 'PUT', 'PATCH', 'DELETE'].includes(req.method) && !req.path.startsWith('/auth')) {
    res.on('finish', () => {
      if (res.statusCode >= 200 && res.statusCode < 300) {
        const entity = req.path.split('/').filter(Boolean)[0] || 'all';
        broadcastSync(entity);
      }
    });
  }
  next();
});

app.get('/api/sync/stream', protect, (req, res) => {
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache, no-transform');
  res.setHeader('Connection', 'keep-alive');
  res.setHeader('X-Accel-Buffering', 'no');
  if (typeof res.flushHeaders === 'function') res.flushHeaders();

  res.write(`data: ${JSON.stringify({ entity: 'connected', ts: Date.now() })}\n\n`);
  syncClients.add(res);

  const heartbeat = setInterval(() => {
    try {
      res.write(': heartbeat\n\n');
    } catch (_) {
      clearInterval(heartbeat);
      syncClients.delete(res);
    }
  }, 25000);

  req.on('close', () => {
    clearInterval(heartbeat);
    syncClients.delete(res);
  });
});

// Mount routers
app.use('/api/auth', authRoutes);
app.use('/api/users', userRoutes);
app.use('/api/products', productRoutes);
app.use('/api/master-products', masterProductRoutes);
app.use('/api/categories', categoryRoutes);
app.use('/api/customers', customerRoutes);
app.use('/api/sales', saleRoutes);
app.use('/api/inventory-logs', inventoryRoutes);
app.use('/api/manufacturing', manufacturingRoutes);
app.use('/api/inventory/raw-materials', rawMaterialRoutes);
app.use('/api/recipes', recipeRoutes);
app.use('/api/production-plans', productionPlanRoutes);
app.use('/api/material-issues', materialIssueRoutes);
app.use('/api/quality-control', qualityControlRoutes);
app.use('/api/finished-goods', finishedGoodsRoutes);
app.use('/api/batch-costing', batchCostingRoutes);
app.use('/api/reports', reportsRoutes);
app.use('/api/backup', backupRoutes);

// Initialize Cron Jobs
setupCronJobs();

app.get('/health', (req, res) => {
  res.status(200).json({ status: 'ok', version: '2026.12.25.1', timestamp: new Date().toISOString() });
});

app.get('/', (req, res) => {
  res.send('Captain Masala API is running');
});

const PORT = process.env.PORT || 3000;

const server = app.listen(PORT, '0.0.0.0', () => {
  console.log(`Server running on port ${PORT}`);
});
