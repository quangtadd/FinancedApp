import { Request, Response } from 'express';
import { PrismaClient } from '@prisma/client';

const prisma = new PrismaClient();

// GET /api/stats - Lấy dữ liệu thống kê chi tiết
export const getStats = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const now = new Date();

    // ==============================
    // 1. Thu Chi theo tháng này vs tháng trước (cho Bar Chart so sánh)
    // ==============================
    const thisMonthStart = new Date(now.getFullYear(), now.getMonth(), 1);
    const lastMonthStart = new Date(now.getFullYear(), now.getMonth() - 1, 1);
    const lastMonthEnd = new Date(now.getFullYear(), now.getMonth(), 0, 23, 59, 59);

    // Lấy ID của Personal Wallet
    const personalWallet = await prisma.wallet.findFirst({ where: { userId: user.userId, type: 'PERSONAL' } });
    const pWalletId = personalWallet?.id || -1;

    const thisMonthTxs = await prisma.transaction.findMany({
      where: { userId: user.userId, walletId: pWalletId, transactionDate: { gte: thisMonthStart } },
      include: { category: true }
    });
    const lastMonthTxs = await prisma.transaction.findMany({
      where: { userId: user.userId, walletId: pWalletId, transactionDate: { gte: lastMonthStart, lte: lastMonthEnd } },
      include: { category: true }
    });

    const thisMonthIncome = thisMonthTxs.filter(t => t.type === 'INCOME').reduce((s, t) => s + Number(t.amount), 0);
    const thisMonthExpense = thisMonthTxs.filter(t => t.type === 'EXPENSE').reduce((s, t) => s + Number(t.amount), 0);
    const lastMonthIncome = lastMonthTxs.filter(t => t.type === 'INCOME').reduce((s, t) => s + Number(t.amount), 0);
    const lastMonthExpense = lastMonthTxs.filter(t => t.type === 'EXPENSE').reduce((s, t) => s + Number(t.amount), 0);

    // ==============================
    // 2. Thu Chi theo ngày trong tháng (cho Line Chart xu hướng)
    // ==============================
    const dailyDataThisMonth: Record<number, { income: number; expense: number }> = {};
    const dailyDataLastMonth: Record<number, { income: number; expense: number }> = {};

    for (const tx of thisMonthTxs) {
      const day = new Date(tx.transactionDate).getDate();
      if (!dailyDataThisMonth[day]) dailyDataThisMonth[day] = { income: 0, expense: 0 };
      if (tx.type === 'INCOME') dailyDataThisMonth[day].income += Number(tx.amount);
      else dailyDataThisMonth[day].expense += Number(tx.amount);
    }
    for (const tx of lastMonthTxs) {
      const day = new Date(tx.transactionDate).getDate();
      if (!dailyDataLastMonth[day]) dailyDataLastMonth[day] = { income: 0, expense: 0 };
      if (tx.type === 'INCOME') dailyDataLastMonth[day].income += Number(tx.amount);
      else dailyDataLastMonth[day].expense += Number(tx.amount);
    }

    // ==============================
    // 3. Top 5 danh mục chi tiêu nhiều nhất tháng này (cho Horizontal Bar Chart)
    // ==============================
    const categoryExpenseMap: Record<string, number> = {};
    for (const tx of thisMonthTxs) {
      if (tx.type === 'EXPENSE') {
        const name = tx.category?.name || 'Khác';
        categoryExpenseMap[name] = (categoryExpenseMap[name] || 0) + Number(tx.amount);
      }
    }
    const topExpenseCategories = Object.entries(categoryExpenseMap)
      .sort((a, b) => b[1] - a[1])
      .slice(0, 5)
      .map(([name, amount]) => ({ name, amount }));

    // ==============================
    // 4. Thu Chi theo 6 tháng gần nhất (cho Bar Chart xu hướng dài hạn)
    // ==============================
    const monthlyTrend: Array<{ month: string; income: number; expense: number }> = [];
    for (let i = 5; i >= 0; i--) {
      const m = new Date(now.getFullYear(), now.getMonth() - i, 1);
      const mEnd = new Date(now.getFullYear(), now.getMonth() - i + 1, 0, 23, 59, 59);
      const txs = await prisma.transaction.findMany({
        where: { userId: user.userId, walletId: pWalletId, transactionDate: { gte: m, lte: mEnd } }
      });
      const inc = txs.filter(t => t.type === 'INCOME').reduce((s, t) => s + Number(t.amount), 0);
      const exp = txs.filter(t => t.type === 'EXPENSE').reduce((s, t) => s + Number(t.amount), 0);
      monthlyTrend.push({
        month: `${m.getMonth() + 1}/${m.getFullYear()}`,
        income: inc,
        expense: exp
      });
    }

    // ==============================
    // 5. Tỷ lệ tiết kiệm (Savings Rate = (Income - Expense) / Income * 100)
    // ==============================
    const savingsRate = thisMonthIncome > 0 ? ((thisMonthIncome - thisMonthExpense) / thisMonthIncome * 100) : 0;

    res.status(200).json({
      status: 'success',
      data: {
        comparison: {
          thisMonth: { income: thisMonthIncome, expense: thisMonthExpense },
          lastMonth: { income: lastMonthIncome, expense: lastMonthExpense }
        },
        dailyThisMonth: dailyDataThisMonth,
        dailyLastMonth: dailyDataLastMonth,
        topExpenseCategories,
        monthlyTrend,
        savingsRate: Math.round(savingsRate * 100) / 100
      }
    });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};
