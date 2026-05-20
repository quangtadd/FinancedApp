import { Request, Response } from 'express';
import { PrismaClient } from '@prisma/client';

const prisma = new PrismaClient();

// GET /api/budgets - Lấy danh sách hạn mức của user
export const getBudgets = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const now = new Date();
    const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);
    const endOfMonth = new Date(now.getFullYear(), now.getMonth() + 1, 0, 23, 59, 59);

    const budgets = await prisma.budget.findMany({
      where: { userId: user.userId },
      include: { category: true },
      orderBy: { id: 'desc' },
    });

    // Lấy ví cá nhân
    const personalWallet = await prisma.wallet.findFirst({
      where: { userId: user.userId, type: 'PERSONAL' },
    });

    // Tính chi tiêu thực tế trong tháng theo category
    const result = await Promise.all(
      budgets.map(async (budget) => {
        const spent = await prisma.transaction.aggregate({
          where: {
            userId: user.userId,
            walletId: personalWallet?.id,
            categoryId: budget.categoryId,
            type: 'EXPENSE',
            transactionDate: { gte: startOfMonth, lte: endOfMonth },
          },
          _sum: { amount: true },
        });
        const spentAmount = Number(spent._sum.amount || 0);
        const budgetAmount = Number(budget.amount);
        const percentage = budgetAmount > 0 ? (spentAmount / budgetAmount) * 100 : 0;
        return {
          ...budget,
          amount: budgetAmount,
          spentAmount,
          percentage: Math.round(percentage),
          isOver: spentAmount > budgetAmount,
          isNearLimit: percentage >= 80 && spentAmount <= budgetAmount,
        };
      })
    );

    res.status(200).json({ status: 'success', data: result });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// POST /api/budgets - Đặt hạn mức cho danh mục
export const setBudget = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { categoryName, amount } = req.body;

    if (!categoryName || !amount || Number(amount) <= 0) {
      res.status(400).json({ status: 'error', message: 'Thiếu thông tin hạn mức!' });
      return;
    }

    const now = new Date();
    const startDate = new Date(now.getFullYear(), now.getMonth(), 1);
    const endDate = new Date(now.getFullYear(), now.getMonth() + 1, 0);

    // Lấy hoặc tạo category
    let category = await prisma.category.findFirst({
      where: { userId: user.userId, name: categoryName, type: 'EXPENSE' },
    });
    if (!category) {
      category = await prisma.category.create({
        data: { userId: user.userId, name: categoryName, type: 'EXPENSE', iconCode: 'category', colorHex: '#000000' },
      });
    }

    // Upsert budget (1 category chỉ có 1 budget hiện tại)
    const existing = await prisma.budget.findFirst({
      where: { userId: user.userId, categoryId: category.id },
    });

    let budget;
    if (existing) {
      budget = await prisma.budget.update({
        where: { id: existing.id },
        data: { amount: Number(amount), startDate, endDate },
      });
    } else {
      budget = await prisma.budget.create({
        data: {
          userId: user.userId,
          categoryId: category.id,
          amount: Number(amount),
          startDate,
          endDate,
        },
      });
    }

    res.status(200).json({ status: 'success', data: budget, message: 'Đã đặt hạn mức chi tiêu!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// DELETE /api/budgets/:id - Xóa hạn mức
export const deleteBudget = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    await prisma.budget.deleteMany({
      where: { id: Number(id), userId: user.userId },
    });

    res.status(200).json({ status: 'success', message: 'Đã xóa hạn mức!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Kiểm tra hạn mức sau khi thêm giao dịch → tạo notification nếu cần
export const checkBudgetAfterTransaction = async (
  userId: number,
  categoryId: number,
  walletId: number,
): Promise<{ type: 'NEAR' | 'OVER' | null; message: string | null }> => {
  try {
    const now = new Date();
    const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);
    const endOfMonth = new Date(now.getFullYear(), now.getMonth() + 1, 0, 23, 59, 59);

    const budget = await prisma.budget.findFirst({
      where: { userId, categoryId },
      include: { category: true },
    });

    if (!budget) return { type: null, message: null };

    const spent = await prisma.transaction.aggregate({
      where: {
        userId,
        walletId,
        categoryId,
        type: 'EXPENSE',
        transactionDate: { gte: startOfMonth, lte: endOfMonth },
      },
      _sum: { amount: true },
    });

    const spentAmount = Number(spent._sum.amount || 0);
    const budgetAmount = Number(budget.amount);
    const percentage = (spentAmount / budgetAmount) * 100;

    if (spentAmount > budgetAmount) {
      const message = `⚠️ Bạn đã vượt hạn mức chi tiêu cho danh mục "${budget.category.name}"! Đã chi: ${spentAmount.toLocaleString('vi-VN')}đ / Hạn mức: ${budgetAmount.toLocaleString('vi-VN')}đ`;
      await prisma.userNotification.create({
        data: {
          userId,
          message,
          type: 'BUDGET_OVER',
          isRead: false,
          status: 'PENDING',
        },
      });
      return { type: 'OVER', message };
    } else if (percentage >= 80) {
      const message = `🔔 Bạn đã dùng ${Math.round(percentage)}% hạn mức chi tiêu danh mục "${budget.category.name}" (${spentAmount.toLocaleString('vi-VN')}đ / ${budgetAmount.toLocaleString('vi-VN')}đ)`;
      await prisma.userNotification.create({
        data: {
          userId,
          message,
          type: 'BUDGET_NEAR',
          isRead: false,
          status: 'PENDING',
        },
      });
      return { type: 'NEAR', message };
    }

    return { type: null, message: null };
  } catch {
    return { type: null, message: null };
  }
};
// GET /api/budgets/categories - Lấy danh sách danh mục CHI tiêu (cả của user và global)
export const getExpenseCategories = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;

    // Lấy tất cả categoryId mà user này đã từng dùng trong giao dịch CHI
    const usedInTransactions = await prisma.transaction.findMany({
      where: { userId: user.userId, type: 'EXPENSE' },
      select: { categoryId: true },
      distinct: ['categoryId'],
    });
    const usedCategoryIds = usedInTransactions.map((t) => t.categoryId);

    // Lấy danh mục: (thuộc user) HOẶC (global - userId null) HOẶC (đã từng dùng)
    const categories = await prisma.category.findMany({
      where: {
        type: 'EXPENSE',
        OR: [
          { userId: user.userId },
          { userId: null },
          { id: { in: usedCategoryIds } },
        ],
      },
      orderBy: { name: 'asc' },
    });

    // Loại trùng tên (ưu tiên category của user)
    const seen = new Set<string>();
    const unique = categories.filter((c) => {
      if (seen.has(c.name)) return false;
      seen.add(c.name);
      return true;
    });

    res.status(200).json({ status: 'success', data: unique });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};
