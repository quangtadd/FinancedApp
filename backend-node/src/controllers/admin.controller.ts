import { Request, Response } from 'express';
import jwt from 'jsonwebtoken';
import prisma from '../lib/prisma';


// ─── ADMIN LOGIN ───────────────────────────────────────────────────────────────
export const adminLogin = async (req: Request, res: Response): Promise<void> => {
  try {
    const { username, password } = req.body;
    const adminUsername = process.env.ADMIN_USERNAME || 'admin';
    const adminPassword = process.env.ADMIN_PASSWORD || 'admin';

    if (username !== adminUsername || password !== adminPassword) {
      res.status(401).json({ status: 'error', message: 'Sai tên đăng nhập hoặc mật khẩu Admin!' });
      return;
    }

    const token = jwt.sign(
      { userId: 0, email: 'admin@moneyflow.local', role: 'ADMIN' },
      process.env.JWT_SECRET || 'super-secret-key-financeapp-12345',
      { expiresIn: '8h' }
    );

    // Ghi log đăng nhập
    await (prisma as any).systemLog.create({
      data: {
        level: 'INFO',
        category: 'AUTH',
        message: `Admin đã đăng nhập từ IP: ${String(req.ip ?? 'unknown')}`,
      }
    });

    res.json({ status: 'success', data: { token } });
  } catch (err: any) {
    res.status(500).json({ status: 'error', message: err.message });
  }
};

// ─── DASHBOARD STATS ───────────────────────────────────────────────────────────
export const getDashboardStats = async (req: Request, res: Response): Promise<void> => {
  try {
    const now = new Date();
    const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);

    const [totalUsers, newUsersThisMonth, totalTransactions, totalActiveUsers, recentLogs] = await Promise.all([
      prisma.user.count(),
      prisma.user.count({ where: { createdAt: { gte: startOfMonth } } }),
      prisma.transaction.count(),
      prisma.user.count({ where: { isActive: true } as any }),
      (prisma as any).systemLog.findMany({
        orderBy: { createdAt: 'desc' },
        take: 5,
      }),
    ]);

    // Thống kê user mới theo 6 tháng gần nhất
    const userGrowth = [];
    for (let i = 5; i >= 0; i--) {
      const month = new Date(now.getFullYear(), now.getMonth() - i, 1);
      const nextMonth = new Date(now.getFullYear(), now.getMonth() - i + 1, 1);
      const count = await prisma.user.count({
        where: { createdAt: { gte: month, lt: nextMonth } }
      });
      userGrowth.push({
        month: month.toLocaleString('vi-VN', { month: 'short', year: 'numeric' }),
        count
      });
    }

    res.json({
      status: 'success',
      data: {
        totalUsers,
        newUsersThisMonth,
        totalTransactions,
        totalActiveUsers,
        bannedUsers: totalUsers - totalActiveUsers,
        userGrowth,
        recentLogs,
      }
    });
  } catch (err: any) {
    res.status(500).json({ status: 'error', message: err.message });
  }
};

// ─── GET ALL USERS ─────────────────────────────────────────────────────────────
export const getUsers = async (req: Request, res: Response): Promise<void> => {
  try {
    const page = parseInt(req.query.page as string) || 1;
    const limit = parseInt(req.query.limit as string) || 20;
    const search = (req.query.search as string) || '';
    const skip = (page - 1) * limit;

    const where = search
      ? {
          OR: [
            { email: { contains: search } },
            { full_name: { contains: search } },
          ]
        }
      : {};

    const [users, total] = await Promise.all([
      prisma.user.findMany({
        where,
        skip,
        take: limit,
        orderBy: { createdAt: 'desc' },
        select: {
          id: true,
          email: true,
          full_name: true,
          createdAt: true,
          role: true,
          isActive: true,
          _count: { select: { transactions: true, wallets: true } },
        } as any,
      }),
      prisma.user.count({ where }),
    ]);

    res.json({
      status: 'success',
      data: { users, total, page, totalPages: Math.ceil(total / limit) }
    });
  } catch (err: any) {
    res.status(500).json({ status: 'error', message: err.message });
  }
};

// ─── TOGGLE USER STATUS (LOCK/UNLOCK) ─────────────────────────────────────────
export const toggleUserStatus = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = parseInt(req.params['id'] as string);
    const user = await prisma.user.findUnique({ where: { id: userId } }) as any;
    if (!user) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy user!' });
      return;
    }

    const newStatus = !user.isActive;
    await prisma.user.update({
      where: { id: userId },
      data: { isActive: newStatus } as any,
    });

    // Ghi log
    await (prisma as any).systemLog.create({
      data: {
        level: 'WARN',
        category: 'AUTH',
        message: `Admin ${newStatus ? 'mở khóa' : 'khóa'} tài khoản user #${userId} (${user.email})`,
        userId,
      }
    });

    res.json({
      status: 'success',
      message: newStatus ? `Đã mở khóa tài khoản ${user.email}` : `Đã khóa tài khoản ${user.email}`,
      data: { isActive: newStatus }
    });
  } catch (err: any) {
    res.status(500).json({ status: 'error', message: err.message });
  }
};

// ─── GET SYSTEM LOGS ──────────────────────────────────────────────────────────
export const getLogs = async (req: Request, res: Response): Promise<void> => {
  try {
    const page = parseInt(req.query.page as string) || 1;
    const limit = parseInt(req.query.limit as string) || 50;
    const category = req.query.category as string;
    const skip = (page - 1) * limit;

    const where = category ? { category } : {};

    const [logs, total] = await Promise.all([
      (prisma as any).systemLog.findMany({
        where,
        skip,
        take: limit,
        orderBy: { createdAt: 'desc' },
      }),
      (prisma as any).systemLog.count({ where }),
    ]);

    res.json({
      status: 'success',
      data: { logs, total, page, totalPages: Math.ceil(total / limit) }
    });
  } catch (err: any) {
    res.status(500).json({ status: 'error', message: err.message });
  }
};
