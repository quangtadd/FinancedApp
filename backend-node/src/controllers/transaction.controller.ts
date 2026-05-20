import { Request, Response } from 'express';
import { PrismaClient } from '@prisma/client';
import { checkBudgetAfterTransaction } from './budget.controller';

const prisma = new PrismaClient();

// GET /api/transactions - Lấy danh sách giao dịch + số dư
export const getTransactions = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const filter = (req.query.filter as string) || 'month';
    const customDateStr = req.query.date as string;

    const now = new Date();
    let startDate = new Date();
    let endDate = new Date();
    let isRange = false;

    if (filter === 'day') {
      startDate.setHours(0, 0, 0, 0);
      endDate.setHours(23, 59, 59, 999);
      isRange = true;
    } else if (filter === 'week') {
      const day = startDate.getDay();
      const diff = startDate.getDate() - day + (day === 0 ? -6 : 1);
      startDate.setDate(diff);
      startDate.setHours(0, 0, 0, 0);
    } else if (filter === 'custom_date' && customDateStr) {
      startDate = new Date(customDateStr);
      startDate.setHours(0, 0, 0, 0);
      endDate = new Date(customDateStr);
      endDate.setHours(23, 59, 59, 999);
      isRange = true;
    } else {
      // Month
      startDate = new Date(now.getFullYear(), now.getMonth(), 1);
    }

    // Lấy ví cá nhân của user
    const personalWallet = await prisma.wallet.findFirst({
      where: { userId: user.userId, type: 'PERSONAL' }
    });

    if (!personalWallet) {
      res.status(200).json({ status: 'success', data: { transactions: [], balance: 0, totalIncome: 0, totalExpense: 0 } });
      return;
    }

    const transactionDateCondition = isRange ? { gte: startDate, lte: endDate } : { gte: startDate };

    const transactions = await prisma.transaction.findMany({
      where: {
        userId: user.userId,
        walletId: personalWallet.id,
        transactionDate: transactionDateCondition
      },
      include: { category: true },
      orderBy: { transactionDate: 'desc' },
    });

    const allTransactions = await prisma.transaction.findMany({
      where: { userId: user.userId, walletId: personalWallet.id }
    });

    const balance = allTransactions.reduce((sum, t) => {
      return t.type === 'INCOME' ? sum + Number(t.amount) : sum - Number(t.amount);
    }, 0);

    if (Number(personalWallet.balance) !== balance) {
      await prisma.wallet.update({
        where: { id: personalWallet.id },
        data: { balance }
      });
    }

    const totalIncome = transactions
      .filter(t => t.type === 'INCOME')
      .reduce((sum, t) => sum + Number(t.amount), 0);
    const totalExpense = transactions
      .filter(t => t.type === 'EXPENSE')
      .reduce((sum, t) => sum + Number(t.amount), 0);

    res.status(200).json({
      status: 'success',
      data: { transactions, balance, totalIncome, totalExpense }
    });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// POST /api/transactions - Thêm giao dịch mới
export const addTransaction = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { amount, type, categoryName, note } = req.body;

    if (!amount || !type || !categoryName) {
      res.status(400).json({ status: 'error', message: 'Thiếu thông tin bắt buộc!' });
      return;
    }

    // 1. Lấy hoặc tạo Ví tiền mặc định
    let wallet = await prisma.wallet.findFirst({ where: { userId: user.userId, type: 'PERSONAL' } });
    if (!wallet) {
      wallet = await prisma.wallet.create({
        data: { userId: user.userId, name: 'Ví Tiền Mặt', balance: 0, type: 'PERSONAL' },
      });
    }

    // 2. Lấy hoặc tạo Category
    let category = await prisma.category.findFirst({
      where: { userId: user.userId, name: categoryName, type }
    });
    if (!category) {
      category = await prisma.category.create({
        data: { userId: user.userId, name: categoryName, type, iconCode: 'category', colorHex: '#000000' }
      });
    }

    // 3. Tính toán và kiểm tra số dư
    const currentBalance = Number(wallet.balance);
    const numericAmount = Number(amount);

    // Đã thay đổi: Cho phép tài khoản âm, bỏ kiểm tra số dư > số chi tiêu.

    const newBalance = type === 'EXPENSE' ? currentBalance - numericAmount : currentBalance + numericAmount;

    // 4. Tạo Giao dịch
    const transaction = await prisma.transaction.create({
      data: {
        userId: user.userId,
        walletId: wallet.id,
        categoryId: category.id,
        amount: numericAmount,
        type,
        note: note || '',
        transactionDate: new Date(),
      }
    });

    // 5. Cập nhật Ví tiền
    await prisma.wallet.update({
      where: { id: wallet.id },
      data: { balance: newBalance }
    });

    // 6. Kiểm tra hạn mức ngân sách (chỉ cho giao dịch CHI)
    let budgetAlert: { type: 'NEAR' | 'OVER' | null; message: string | null } = { type: null, message: null };
    if (type === 'EXPENSE') {
      budgetAlert = await checkBudgetAfterTransaction(user.userId, category.id, wallet.id);
    }

    res.status(200).json({
      status: 'success',
      data: transaction,
      message: 'Thêm giao dịch thành công!',
      budgetAlert,
    });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

export const deleteTransaction = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    const tx = await prisma.transaction.findFirst({
      where: { id: Number(id), userId: user.userId },
      include: { category: true }
    });

    if (!tx) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy giao dịch!' });
      return;
    }

    // Không cho phép xóa giao dịch thuộc về hệ thống quỹ hoặc ống heo
    const restrictedCategories = ['Rút quỹ', 'Thêm vào quỹ', 'Nhận từ quỹ', 'Đóng quỹ', 'Bỏ ống heo', 'Góp ống heo', 'Đập heo', 'Nhận từ đập heo'];
    if (tx.category && restrictedCategories.includes(tx.category.name)) {
      res.status(403).json({ status: 'error', message: 'Bạn không thể xóa lịch sử giao dịch liên quan đến quỹ hoặc ống heo!' });
      return;
    }

    // Không cho phép xóa giao dịch quá 24 giờ
    const now = new Date();
    const created = new Date(tx.createdAt);
    const diffHours = (now.getTime() - created.getTime()) / (1000 * 60 * 60);
    if (diffHours > 24) {
      res.status(403).json({ status: 'error', message: 'Chỉ có thể xóa giao dịch trong vòng 24 giờ kể từ khi tạo!' });
      return;
    }

    const wallet = await prisma.wallet.findUnique({ where: { id: tx.walletId } });
    if (wallet) {
      const currentBalance = Number(wallet.balance);
      const txAmount = Number(tx.amount);
      // Hoàn lại tiền: Giảm số dư nếu là Thu, tăng số dư nếu là Chi
      const newBalance = tx.type === 'INCOME' ? currentBalance - txAmount : currentBalance + txAmount;

      await prisma.wallet.update({
        where: { id: wallet.id },
        data: { balance: newBalance }
      });
    }

    await prisma.transaction.delete({
      where: { id: tx.id }
    });

    res.status(200).json({ status: 'success', message: 'Hủy giao dịch thành công và hoàn lại tiền!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};
