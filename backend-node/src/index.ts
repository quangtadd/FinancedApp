import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import dotenv from 'dotenv';
import http from 'http';
import authRoutes from './routes/auth.routes';
import transactionRoutes from './routes/transaction.routes';
import chatRoutes from './routes/chat.routes';
import fundRoutes from './routes/fund.routes';
import notificationRoutes from './routes/notification.routes';
import statsRoutes from './routes/stats.routes';
import budgetRoutes from './routes/budget.routes';
import piggyBankRoutes from './routes/piggy_bank.routes';
import reminderRoutes from './routes/reminder.routes';
import debtRoutes from './routes/debt.routes';
import billRoutes from './routes/bill.routes';
import adminRoutes from './routes/admin.routes';
import { startReminderScheduler } from './scheduler/reminder';
import { startAutoDepositScheduler } from './scheduler/autoDeposit';
import { initSocketIO } from './services/socket.service';
import { globalLimiter } from './middlewares/rateLimiter.middleware';
import prisma from './lib/prisma';
import path from 'path';

dotenv.config();

// Bắt lỗi toàn cục - tránh server tự thoát
process.on('unhandledRejection', (reason, promise) => {
  console.error('❌ Unhandled Rejection tại:', promise, 'Lý do:', reason);
});
process.on('uncaughtException', (err) => {
  console.error('❌ Uncaught Exception:', err);
});

const app = express();
const port = process.env.PORT || 3000;

// ━━━ Helmet - HTTP Security Headers ━━━━━━━━━━━━━━━━━━━━━━━━━━━
// Bảo vệ chống: XSS, Clickjacking, MIME sniffing, v.v.
app.use(helmet({
  crossOriginEmbedderPolicy: false,  // Tắt để không chặn Socket.IO
  contentSecurityPolicy: false,       // Tắt CSP cho phép Admin UI hoạt động
}));

// ━━━ CORS ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
app.use(cors({
  origin: [
    'http://localhost:3000',
    'http://10.0.2.2:3000',   // Android Emulator
    'http://localhost:8088',  // phpMyAdmin
  ],
  methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization'],
  credentials: true,
}));
app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true, limit: '10mb' }));

// ━━━ Rate Limiting toàn cục ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// Tất cả /api/* đều giới hạn 200 request / 15 phút mỗi IP
app.use('/api/', globalLimiter);

// Routing
app.use('/api/auth', authRoutes);
app.use('/api/transactions', transactionRoutes);
app.use('/api/chat', chatRoutes);
app.use('/api/funds', fundRoutes);
app.use('/api/notifications', notificationRoutes);
app.use('/api/stats', statsRoutes);
app.use('/api/budgets', budgetRoutes);
app.use('/api/piggy_banks', piggyBankRoutes);
app.use('/api/reminders', reminderRoutes);
app.use('/api/debts', debtRoutes);
app.use('/api/bills', billRoutes);
app.use('/api/admin', adminRoutes);

// Serve shared static assets (logo, images, ...)
app.use('/assets', express.static(path.join(__dirname, '../public/assets')));
// Serve Admin Dashboard static files
app.use('/admin', express.static(path.join(__dirname, '../public/admin')));

app.get('/api/health', (req, res) => {
  res.json({ status: 'ok', message: 'FinanceApp API is running!' });
});

// Tạo HTTP server từ Express app và gắn Socket.IO
const httpServer = http.createServer(app);
initSocketIO(httpServer);

// Start listener
httpServer.listen(port, () => {
  console.log(`✅ Server is running at http://localhost:${port}`);
  console.log(`🔌 Socket.IO đã sẵn sàng tại ws://localhost:${port}`);
  // Khởi động bộ lập lịch nhắc nhở hàng ngày
  startReminderScheduler();
  startAutoDepositScheduler();
});

// ━━━ Graceful Shutdown ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
const shutdown = async (signal: string) => {
  console.log(`\n⚠️ [${signal}] Đang tắt server...`);
  await prisma.$disconnect();
  console.log('✅ Đã ngắt kết nối Database an toàn.');
  process.exit(0);
};

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT',  () => shutdown('SIGINT'));

// Giữ process sống vĩnh viễn
setInterval(() => {}, 1000 * 60 * 60);
