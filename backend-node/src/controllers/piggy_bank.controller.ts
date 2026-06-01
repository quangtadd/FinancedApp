import { Request, Response } from 'express';
import prisma from '../lib/prisma';
import { emitToUser } from '../services/socket.service';

// Create a new Piggy Bank
export const createPiggyBank = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { name } = req.body;

    const piggyBank = await prisma.wallet.create({
      data: {
        userId: user.userId,
        name: name || 'Ống Heo Cá Nhân',
        balance: 0,
        // @ts-ignore
        type: 'PIGGY_BANK',
      }
    });

    res.status(200).json({ status: 'success', data: piggyBank, message: 'Đã tạo ống heo!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Get all Piggy Banks for the user
export const getMyPiggyBanks = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;

    const piggyBanks = await prisma.wallet.findMany({
      where: { userId: user.userId, type: 'PIGGY_BANK' as any }
    });

    res.status(200).json({ status: 'success', data: piggyBanks });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Add money to Piggy Bank from Personal Wallet
export const addMoneyToPiggyBank = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;
    const { amount, note } = req.body;
    const numericAmount = Number(amount);

    if (numericAmount <= 0) {
      res.status(400).json({ status: 'error', message: 'Số tiền không hợp lệ.' });
      return;
    }

    const piggyBank = await prisma.wallet.findFirst({ 
      where: { id: Number(id), userId: user.userId, type: 'PIGGY_BANK' as any } 
    });

    if (!piggyBank) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy ống heo.' });
      return;
    }

    let personalWallet = await prisma.wallet.findFirst({
      where: { userId: user.userId, type: 'PERSONAL' }
    });

    if (!personalWallet) {
      personalWallet = await prisma.wallet.create({
        data: { userId: user.userId, name: 'Ví Tiền Mặt', balance: 0, type: 'PERSONAL' },
      });
    }

    const personalBalance = Number(personalWallet.balance);
    const newPersonalBalance = personalBalance - numericAmount;

    const category = await prisma.category.findFirst({ where: { name: 'Bỏ ống heo', type: 'EXPENSE', userId: user.userId } }) || await prisma.category.create({ data: { name: 'Bỏ ống heo', type: 'EXPENSE', userId: user.userId } });

    await prisma.transaction.create({
      data: {
        userId: user.userId,
        walletId: personalWallet.id,
        categoryId: category.id,
        amount: numericAmount,
        type: 'EXPENSE',
        note: `Bỏ ống heo: ${piggyBank.name}`,
        transactionDate: new Date()
      }
    });

    await prisma.wallet.update({
      where: { id: personalWallet.id },
      data: { balance: newPersonalBalance }
    });

    const incomeCategory = await prisma.category.findFirst({ where: { name: 'Góp ống heo', type: 'INCOME', userId: user.userId } }) || await prisma.category.create({ data: { name: 'Góp ống heo', type: 'INCOME', userId: user.userId } });

    await prisma.transaction.create({
      data: {
        userId: user.userId,
        walletId: piggyBank.id,
        categoryId: incomeCategory.id,
        amount: numericAmount,
        type: 'INCOME',
        // @ts-ignore
        note: note || `Góp tiền vào ống heo`,
        transactionDate: new Date()
      }
    });

    const newBalance = Number(piggyBank.balance) + numericAmount;
    await prisma.wallet.update({
      where: { id: piggyBank.id },
      data: { balance: newBalance }
    });

    // 🎉 Kiểm tra đạt mục tiêu ống heo
    // @ts-ignore
    const targetAmount = piggyBank.targetAmount ? Number(piggyBank.targetAmount) : null;
    if (targetAmount && newBalance >= targetAmount) {
      const alreadySent = await (prisma.userNotification as any).findFirst({
        where: { walletId: piggyBank.id, type: 'PIGGY_GOAL_REACHED' }
      });
      if (!alreadySent) {
        const goalNotif = await (prisma.userNotification as any).create({
          data: {
            userId: user.userId,
            walletId: piggyBank.id,
            message: `🎉 Chúc mừng! Ống heo "${piggyBank.name}" đã đạt mục tiêu ${targetAmount.toLocaleString('vi-VN')}₫! Tuyệt vời!`,
            type: 'PIGGY_GOAL_REACHED',
            isRead: false,
            status: 'PENDING',
          }
        });
        // 🔔 Real-time: đẩy thông báo chúc mừng ngay lập tức
        emitToUser(user.userId, 'new_notification', goalNotif);
      }
    }

    res.status(200).json({ status: 'success', message: 'Đã bỏ ống heo!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Withdraw money from Piggy Bank to Personal Wallet
export const withdrawFromPiggyBank = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;
    const { amount, note } = req.body;
    const numericAmount = Number(amount);

    if (numericAmount <= 0) {
      res.status(400).json({ status: 'error', message: 'Số tiền không hợp lệ.' });
      return;
    }

    const piggyBank = await prisma.wallet.findFirst({ 
      where: { id: Number(id), userId: user.userId, type: 'PIGGY_BANK' as any } 
    });

    if (!piggyBank) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy ống heo.' });
      return;
    }

    if (Number(piggyBank.balance) < numericAmount) {
      res.status(400).json({ status: 'error', message: 'Số tiền ống heo không đủ.' });
      return;
    }

    let personalWallet = await prisma.wallet.findFirst({
      where: { userId: user.userId, type: 'PERSONAL' }
    });
    if (!personalWallet) {
      personalWallet = await prisma.wallet.create({
        data: { userId: user.userId, name: 'Ví Tiền Mặt', balance: 0, type: 'PERSONAL' },
      });
    }

    const expenseCategory = await prisma.category.findFirst({ where: { name: 'Đập heo', type: 'EXPENSE', userId: user.userId } }) || await prisma.category.create({ data: { name: 'Đập heo', type: 'EXPENSE', userId: user.userId } });

    await prisma.transaction.create({
      data: {
        userId: user.userId,
        walletId: piggyBank.id,
        categoryId: expenseCategory.id,
        amount: numericAmount,
        type: 'EXPENSE',
        note: note || `Đập ống heo`,
        transactionDate: new Date()
      }
    });

    await prisma.wallet.update({
      where: { id: piggyBank.id },
      data: { balance: Number(piggyBank.balance) - numericAmount }
    });

    const incomeCategory = await prisma.category.findFirst({ where: { name: 'Nhận từ đập heo', type: 'INCOME', userId: user.userId } }) || await prisma.category.create({ data: { name: 'Nhận từ đập heo', type: 'INCOME', userId: user.userId } });

    await prisma.transaction.create({
      data: {
        userId: user.userId,
        walletId: personalWallet.id,
        categoryId: incomeCategory.id,
        amount: numericAmount,
        type: 'INCOME',
        note: note || `Nhận từ ống heo: ${piggyBank.name}`,
        transactionDate: new Date()
      }
    });

    await prisma.wallet.update({
      where: { id: personalWallet.id },
      data: { balance: Number(personalWallet.balance) + numericAmount }
    });

    res.status(200).json({ status: 'success', message: 'Đập ống heo thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Get Piggy Bank Transactions
export const getPiggyBankTransactions = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    const piggyBank = await prisma.wallet.findFirst({ 
      where: { id: Number(id), userId: user.userId, type: 'PIGGY_BANK' as any } 
    });

    if (!piggyBank) {
      res.status(403).json({ status: 'error', message: 'Không có quyền xem.' });
      return;
    }

    const filter = (req.query.filter as string) || 'all';
    let dateFilter: any = {};
    const now = new Date();
    let startDate = new Date();

    if (filter === 'day') {
      startDate.setHours(0, 0, 0, 0);
      dateFilter = { gte: startDate };
    } else if (filter === 'week') {
      const day = startDate.getDay();
      const diff = startDate.getDate() - day + (day === 0 ? -6 : 1);
      startDate.setDate(diff);
      startDate.setHours(0, 0, 0, 0);
      dateFilter = { gte: startDate };
    } else if (filter === 'month') {
      startDate = new Date(now.getFullYear(), now.getMonth(), 1);
      dateFilter = { gte: startDate };
    }

    const txs = await prisma.transaction.findMany({
      where: { 
        walletId: Number(id),
        ...(Object.keys(dateFilter).length > 0 ? { transactionDate: dateFilter } : {})
      },
      include: {
        category: true,
      },
      orderBy: { transactionDate: 'desc' }
    });

    res.status(200).json({ status: 'success', data: txs, piggyBankInfo: piggyBank });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Delete a Piggy Bank (only if balance is 0)
export const deletePiggyBank = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    const piggyBank = await prisma.wallet.findFirst({ 
      where: { id: Number(id), userId: user.userId, type: 'PIGGY_BANK' as any } 
    });

    if (!piggyBank) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy ống heo.' });
      return;
    }

    if (Number(piggyBank.balance) !== 0) {
      res.status(400).json({ status: 'error', message: 'Ống heo còn tiền, không thể xóa. Hãy rút hết tiền trước!' });
      return;
    }

    // Delete all associated transactions first, then the wallet
    await prisma.transaction.deleteMany({ where: { walletId: Number(id) } });
    await prisma.wallet.delete({ where: { id: Number(id) } });

    res.status(200).json({ status: 'success', message: 'Đã xóa ống heo thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// PUT /api/piggy_banks/:id/auto-deposit
export const updatePiggyAutoDeposit = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;
    const { enabled, amount, cron } = req.body;

    const piggyBank = await prisma.wallet.findFirst({
      where: { id: Number(id), userId: user.userId, type: 'PIGGY_BANK' as any }
    });
    if (!piggyBank) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy ống heo.' });
      return;
    }

    await (prisma.wallet as any).update({
      where: { id: Number(id) },
      data: {
        autoDepositEnabled: enabled === true,
        autoDepositAmount: enabled && amount ? Number(amount) : null,
        autoDepositCron: enabled && cron ? cron : null,
      }
    });

    res.status(200).json({ status: 'success', message: 'Đã cập nhật tự động bỏ heo!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// PUT /api/piggy_banks/:id/target
export const setPiggyTarget = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;
    const { targetAmount } = req.body;

    const piggyBank = await prisma.wallet.findFirst({
      where: { id: Number(id), userId: user.userId, type: 'PIGGY_BANK' as any }
    });
    if (!piggyBank) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy ống heo.' });
      return;
    }

    await prisma.wallet.update({
      where: { id: Number(id) },
      // @ts-ignore
      data: { targetAmount: targetAmount ? Number(targetAmount) : null }
    });

    res.status(200).json({ status: 'success', message: 'Đã đặt mục tiêu ống heo!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

