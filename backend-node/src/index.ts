import express from 'express';
import cors from 'cors';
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
import { startReminderScheduler } from './scheduler/reminder';
import { startAutoDepositScheduler } from './scheduler/autoDeposit';
import { initSocketIO } from './services/socket.service';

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

app.use(cors());
app.use(express.json());
app.use(express.urlencoded({ extended: true }));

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

// Giữ process sống vĩnh viễn
setInterval(() => {}, 1000 * 60 * 60);
