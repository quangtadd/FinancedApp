import { Request, Response } from 'express';
import prisma from '../lib/prisma';
import { emitToUser } from '../services/socket.service';

// Create a new Fund
export const createFund = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { name, targetAmount } = req.body;

    const token = Math.random().toString(36).substring(2, 8).toUpperCase();
    const uniqueTime = Date.now().toString().slice(-4);
    const inviteCode = `F-${token}-${uniqueTime}`;

    const fund = await prisma.wallet.create({
      data: {
        userId: user.userId,
        name: name || 'Quỹ Chung',
        balance: 0,
        type: 'FUND',
        // @ts-ignore
        targetAmount: targetAmount ? Number(targetAmount) : null,
        // @ts-ignore
        inviteCode: inviteCode,
      }
    });

    // Automatically make the creator an OWNER
    await prisma.fundMember.create({
      data: {
        walletId: fund.id,
        userId: user.userId,
        // @ts-ignore
        role: 'OWNER'
      }
    });

    res.status(200).json({ status: 'success', data: fund, message: 'Đã tạo quỹ!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Join Fund by Invite Code
export const joinFundByCode = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { inviteCode } = req.body;

    if (!inviteCode) {
      res.status(400).json({ status: 'error', message: 'Vui lòng cung cấp mã mời.' });
      return;
    }

    // @ts-ignore
    const fund = await prisma.wallet.findFirst({
      where: { inviteCode: inviteCode, type: 'FUND' }
    });

    if (!fund) {
      res.status(404).json({ status: 'error', message: 'Mã mời không hợp lệ.' });
      return;
    }

    const existingMember = await prisma.fundMember.findFirst({
      where: { walletId: fund.id, userId: user.userId }
    });

    if (existingMember) {
      res.status(400).json({ status: 'error', message: 'Bạn đã ở trong quỹ này rồi.' });
      return;
    }

    await prisma.fundMember.create({
      data: {
        walletId: fund.id,
        userId: user.userId,
        // @ts-ignore
        role: 'MEMBER'
      }
    });

    res.status(200).json({ status: 'success', message: 'Tham gia quỹ thành công!', data: fund });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Invite user to Fund
export const inviteToFund = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params; // wallet ID
    const { email } = req.body;

    // Must be Owner or Member to invite? Let's check if the person is a member
    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId }
    });

    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Bạn không có quyền mời vào quỹ.' });
      return;
    }

    const targetUser = await prisma.user.findUnique({ where: { email } });
    if (!targetUser) {
      res.status(404).json({ status: 'error', message: 'Email người dùng không tồn tại trong hệ thống.' });
      return;
    }

    const fund = await prisma.wallet.findUnique({ where: { id: Number(id) } });

    // Check if already invited or member
    const existingMember = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: targetUser.id }
    });
    if (existingMember) {
       res.status(400).json({ status: 'error', message: 'Người này đã ở trong quỹ.' });
       return;
    }

    // @ts-ignore
    await prisma.userNotification.create({
      data: {
        userId: targetUser.id,
        senderId: user.userId,
        walletId: Number(id),
        message: `mời bạn tham gia quỹ '${fund?.name}'`,
        type: 'FUND_INVITATION'
      }
    });

    res.status(200).json({ status: 'success', message: 'Đã gửi lời mời tham gia quỹ!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Get all Funds user is a part of
export const getMyFunds = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;

    const memberships = await prisma.fundMember.findMany({
      where: { userId: user.userId },
      include: { wallet: true }
    });

    const funds = memberships.map(m => m.wallet).filter(w => (w as any).type === 'FUND');

    res.status(200).json({ status: 'success', data: funds });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Add money to Fund (Transfer from Personal Wallet to Fund Wallet)
export const addMoneyToFund = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;
    const { amount, note } = req.body;
    const numericAmount = Number(amount);

    // Get Fund
    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId }
    });
    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Không có quyền truy cập quỹ.' });
      return;
    }

    const fund = await prisma.wallet.findUnique({ where: { id: Number(id) } });

    // Get or create personal wallet
    let personalWallet = await prisma.wallet.findFirst({
      where: { userId: user.userId, type: 'PERSONAL' }
    });

    if (!personalWallet) {
      personalWallet = await prisma.wallet.create({
        data: { userId: user.userId, name: 'Ví Tiền Mặt', balance: 0, type: 'PERSONAL' },
      });
    }

    if (!fund) throw new Error('Fund not found');

    // Mất tiền ở ví cá nhân (Tạo transaction)
    const personalBalance = Number(personalWallet.balance);
    const newPersonalBalance = personalBalance - numericAmount;

    // Tìm Category cho Chi/Thu
    const category = await prisma.category.findFirst({ where: { name: 'Thêm vào quỹ', type: 'EXPENSE' } }) 
      || await prisma.category.create({ data: { name: 'Thêm vào quỹ', type: 'EXPENSE', userId: user.userId } });

    await prisma.wallet.update({
      where: { id: personalWallet.id },
      data: { balance: newPersonalBalance }
    });

    await prisma.transaction.create({
      data: {
        userId: user.userId,
        walletId: personalWallet.id,
        categoryId: category.id,
        amount: numericAmount,
        type: 'EXPENSE',
        note: `Đóng góp vào quỹ: ${fund.name}`,
        transactionDate: new Date()
      }
    });

    // Thêm tiền vào Fund (Income)
    const fundIncomeCategory = await prisma.category.findFirst({ where: { name: 'Đóng quỹ', type: 'INCOME' } }) 
      || await prisma.category.create({ data: { name: 'Đóng quỹ', type: 'INCOME' } });

    await prisma.transaction.create({
      data: {
        userId: user.userId, // Record who added it
        walletId: fund.id,
        categoryId: fundIncomeCategory.id,
        amount: numericAmount,
        type: 'INCOME',
        // @ts-ignore
        note: note || `Đóng góp từ user ${user.userId}`,
        transactionDate: new Date()
      }
    });

    // Update fund balance
    const fundBalance = Number(fund.balance);
    const newFundBalance = fundBalance + numericAmount;
    await prisma.wallet.update({
      where: { id: fund.id },
      data: { balance: newFundBalance }
    });

    // 🎉 Kiểm tra đạt mục tiêu quỹ
    // @ts-ignore
    const targetAmount = fund.targetAmount ? Number(fund.targetAmount) : null;
    if (targetAmount && newFundBalance >= targetAmount) {
      // Kiểm tra chưa gửi thông báo này (tránh gửi trùng)
      const alreadySent = await (prisma.userNotification as any).findFirst({
        where: { walletId: fund.id, type: 'FUND_GOAL_REACHED' }
      });

      if (!alreadySent) {
        const allMembers = await prisma.fundMember.findMany({
          where: { walletId: fund.id }
        });

        for (const member of allMembers) {
          const goalNotif = await (prisma.userNotification as any).create({
            data: {
              userId: member.userId,
              senderId: user.userId,
              walletId: fund.id,
              message: `🎉 Chúc mừng! Quỹ "${fund.name}" đã đạt mục tiêu ${targetAmount.toLocaleString('vi-VN')}₫! Cả nhóm thật tuyệt vời!`,
              type: 'FUND_GOAL_REACHED',
              isRead: false,
              status: 'PENDING',
            }
          });
          // 🔔 Real-time: đẩy thông báo chúc mừng tới từng thành viên
          emitToUser(member.userId, 'new_notification', goalNotif);
        }
      }
    }

    res.status(200).json({ status: 'success', message: 'Đã thêm tiền vào quỹ!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};


// Withdraw money from Fund to Personal Wallet
export const withdrawFromFund = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;
    const { amount, note } = req.body;
    const numericAmount = Number(amount);

    if (numericAmount <= 0) {
      res.status(400).json({ status: 'error', message: 'Số tiền không hợp lệ.' });
      return;
    }

    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId }
    });
    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Không có quyền truy cập quỹ.' });
      return;
    }

    const fund = await prisma.wallet.findUnique({ where: { id: Number(id) } });
    if (!fund) throw new Error('Fund not found');

    if (Number(fund.balance) < numericAmount) {
      res.status(400).json({ status: 'error', message: 'Số dư quỹ không đủ.' });
      return;
    }

    // Lấy tổng số tiền user đã ĐÓNG
    const deposits = await prisma.transaction.aggregate({
      where: { walletId: fund.id, userId: user.userId, type: 'INCOME' },
      _sum: { amount: true }
    });
    const totalDeposited = Number(deposits._sum.amount || 0);

    // Lấy tổng số tiền user đã RÚT
    const withdrawals = await prisma.transaction.aggregate({
      where: { walletId: fund.id, userId: user.userId, type: 'EXPENSE' },
      _sum: { amount: true }
    });
    const totalWithdrawn = Number(withdrawals._sum.amount || 0);

    const netContribution = totalDeposited - totalWithdrawn;

    const pendingReqs = await (prisma as any).fundWithdrawRequest.aggregate({
      where: { walletId: fund.id, userId: user.userId, status: 'PENDING' },
      _sum: { amount: true }
    });
    const pendingAmount = Number(pendingReqs._sum.amount || 0);

    if (numericAmount > (netContribution - pendingAmount)) {
      res.status(400).json({ status: 'error', message: `Bạn chỉ được rút tối đa ${netContribution - pendingAmount}VND (đã trừ các khoản chờ duyệt).` });
      return;
    }

    if (membership.role === 'MEMBER') {
      await (prisma as any).fundWithdrawRequest.create({
        data: {
          walletId: fund.id,
          userId: user.userId,
          amount: numericAmount,
          status: 'PENDING',
          note: note || '',
        }
      });

      // Lấy thông tin người rút
      const requester = await prisma.user.findUnique({ where: { id: user.userId } });
      const requesterName = (requester as any)?.full_name || (requester as any)?.email || `User #${user.userId}`;

      // Gửi thông báo tới tất cả OWNER và CO_OWNER
      const managers = await prisma.fundMember.findMany({
        where: { walletId: fund.id, role: { in: ['OWNER', 'CO_OWNER'] as any } }
      });

      for (const manager of managers) {
        const withdrawNotif = await (prisma.userNotification as any).create({
          data: {
            userId: manager.userId,
            senderId: user.userId,
            walletId: fund.id,
            message: `💸 Yêu cầu rút tiền: "${requesterName}" muốn rút ${numericAmount.toLocaleString('vi-VN')}₫ khỏi quỹ "${fund.name}". Vào quỹ để duyệt!`,
            type: 'WITHDRAW_REQUEST',
            isRead: false,
            status: 'PENDING',
          }
        });
        // 🔔 Real-time: đẩy thông báo yêu cầu rút tới manager ngay lập tức
        emitToUser(manager.userId, 'new_notification', withdrawNotif);
      }

      res.status(200).json({ status: 'success', message: 'Yêu cầu rút tiền đã được gửi và đang chờ trưởng quỹ duyệt!' });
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

    // 1. Quỹ bị mất tiền (EXPENSE)
    const fundExpenseCategory = await prisma.category.findFirst({ where: { name: 'Rút quỹ', type: 'EXPENSE' } }) 
      || await prisma.category.create({ data: { name: 'Rút quỹ', type: 'EXPENSE' } });

    await prisma.transaction.create({
      data: {
        userId: user.userId,
        walletId: fund.id,
        categoryId: fundExpenseCategory.id,
        amount: numericAmount,
        type: 'EXPENSE',
        // @ts-ignore
        note: note || `Rút tiền từ user ${user.userId}`,
        transactionDate: new Date()
      }
    });

    await prisma.wallet.update({
      where: { id: fund.id },
      data: { balance: Number(fund.balance) - numericAmount }
    });

    // 2. Ví cá nhân nhận tiền (INCOME)
    const pIncomeCat = await prisma.category.findFirst({ where: { name: 'Nhận từ quỹ', type: 'INCOME' } }) 
      || await prisma.category.create({ data: { name: 'Nhận từ quỹ', type: 'INCOME', userId: user.userId } });

    await prisma.transaction.create({
      data: {
        userId: user.userId,
        walletId: personalWallet.id,
        categoryId: pIncomeCat.id,
        amount: numericAmount,
        type: 'INCOME',
        note: `Thu hồi từ quỹ: ${fund.name}`,
        transactionDate: new Date()
      }
    });

    await prisma.wallet.update({
      where: { id: personalWallet.id },
      data: { balance: Number(personalWallet.balance) + numericAmount }
    });

    res.status(200).json({ status: 'success', message: 'Rút tiền từ quỹ thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Get Fund Transactions
export const getFundTransactions = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    // verify access
    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId }
    });
    if (!membership) {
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
        user: { select: { id: true, email: true, full_name: true } }
      },
      orderBy: { transactionDate: 'desc' }
    });

    const fund = await prisma.wallet.findUnique({ where: { id: Number(id) } });
    
    // Calculate personal contribution
    const deposits = await prisma.transaction.aggregate({
      where: { walletId: Number(id), userId: user.userId, type: 'INCOME' },
      _sum: { amount: true }
    });
    const withdraws = await prisma.transaction.aggregate({
      where: { walletId: Number(id), userId: user.userId, type: 'EXPENSE' },
      _sum: { amount: true }
    });
    const myContribution = Number(deposits._sum.amount || 0) - Number(withdraws._sum.amount || 0);

    res.status(200).json({ status: 'success', data: txs, fundInfo: fund, myContribution });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Delete a Fund (only if balance is 0 and user is OWNER)
export const deleteFund = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId, role: 'OWNER' }
    });

    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Chỉ chủ quỹ mới có thể xóa quỹ.' });
      return;
    }

    const fund = await prisma.wallet.findUnique({ where: { id: Number(id) } });
    if (!fund) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy quỹ.' });
      return;
    }

    if (Number(fund.balance) !== 0) {
      res.status(400).json({ status: 'error', message: 'Quỹ còn tiền, không thể xóa. Hãy rút hết tiền trước!' });
      return;
    }

    // Delete all relations and transactions first
    await prisma.transaction.deleteMany({ where: { walletId: Number(id) } });
    await prisma.fundMember.deleteMany({ where: { walletId: Number(id) } });
    await prisma.userNotification.deleteMany({ where: { walletId: Number(id) } });
    await prisma.wallet.delete({ where: { id: Number(id) } });

    res.status(200).json({ status: 'success', message: 'Đã xóa quỹ thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// GET /api/funds/:id/my-max-withdraw — Số tiền tối đa user có thể rút từ quỹ này
export const getMyMaxWithdraw = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId }
    });
    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Không có quyền truy cập quỹ.' });
      return;
    }

    const fund = await prisma.wallet.findUnique({ where: { id: Number(id) } });
    if (!fund) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy quỹ.' });
      return;
    }

    // Tổng tiền user đã NỘP vào quỹ
    const deposits = await prisma.transaction.aggregate({
      where: { walletId: Number(id), userId: user.userId, type: 'INCOME' },
      _sum: { amount: true }
    });
    const totalDeposited = Number(deposits._sum.amount || 0);

    // Tổng tiền user đã RÚT khỏi quỹ
    const withdrawals = await prisma.transaction.aggregate({
      where: { walletId: Number(id), userId: user.userId, type: 'EXPENSE' },
      _sum: { amount: true }
    });
    const totalWithdrawn = Number(withdrawals._sum.amount || 0);

    // Phần còn lại user có thể rút (không được vượt số dư thực của quỹ)
    const netContribution = Math.max(0, totalDeposited - totalWithdrawn);
    const fundBalance = Number(fund.balance);
    const maxWithdraw = Math.min(netContribution, fundBalance);

    res.status(200).json({
      status: 'success',
      data: { totalDeposited, totalWithdrawn, netContribution, fundBalance, maxWithdraw }
    });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// GET /api/funds/:id/withdraw-requests (OWNER/CO_OWNER only)
export const getWithdrawRequests = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId, role: { in: ['OWNER', 'CO_OWNER'] } }
    });
    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Bạn không có quyền xem yêu cầu rút tiền.' });
      return;
    }

    const requests = await (prisma as any).fundWithdrawRequest.findMany({
      where: { walletId: Number(id), status: 'PENDING' },
      include: { user: { select: { id: true, full_name: true, email: true } } }
    });
    
    res.status(200).json({ status: 'success', data: requests });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// POST /api/funds/:id/withdraw-requests/:reqId/review
export const reviewWithdrawRequest = async (req: Request, res: Response): Promise<void> => {
   try {
     const user = (req as any).user;
     const { id, reqId } = req.params;
     const { action } = req.body; // 'APPROVE' or 'REJECT'

    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId, role: { in: ['OWNER', 'CO_OWNER'] } }
    });
    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Bạn không có quyền duyệt yêu cầu rút tiền.' });
      return;
    }

     const request = await (prisma as any).fundWithdrawRequest.findUnique({
       where: { id: Number(reqId) }
     });
     if (!request || request.status !== 'PENDING' || request.walletId !== Number(id)) {
        res.status(404).json({ status: 'error', message: 'Không tìm thấy yêu cầu hoặc đã xử lý.' });
        return;
     }

     if (action === 'REJECT') {
        await (prisma as any).fundWithdrawRequest.update({
          where: { id: request.id },
          data: { status: 'REJECTED' }
        });
        res.status(200).json({ status: 'success', message: 'Đã từ chối yêu cầu rút tiền.' });
        return;
     }

     if (action === 'APPROVE') {
        const fund = await prisma.wallet.findUnique({ where: { id: Number(id) } });
        if (!fund || Number(fund.balance) < Number(request.amount)) {
          res.status(400).json({ status: 'error', message: 'Số dư quỹ không đủ để duyệt.' });
          return;
        }

        // Thực hiện giao dịch giống như khi User tự rút
        let personalWallet = await prisma.wallet.findFirst({
          where: { userId: request.userId, type: 'PERSONAL' }
        });
        if (!personalWallet) {
          personalWallet = await prisma.wallet.create({
            data: { userId: request.userId, name: 'Ví Tiền Mặt', balance: 0, type: 'PERSONAL' },
          });
        }

        const fundExpenseCategory = await prisma.category.findFirst({ where: { name: 'Rút quỹ', type: 'EXPENSE' } }) 
          || await prisma.category.create({ data: { name: 'Rút quỹ', type: 'EXPENSE' } });

        await prisma.transaction.create({
          data: {
            userId: request.userId,
            walletId: fund.id,
            categoryId: fundExpenseCategory.id,
            amount: request.amount,
            type: 'EXPENSE',
            // @ts-ignore
            note: request.note || `Rút tiền từ user ${request.userId} (Được duyệt)`,
            transactionDate: new Date()
          }
        });

        await prisma.wallet.update({
          where: { id: fund.id },
          data: { balance: Number(fund.balance) - Number(request.amount) }
        });

        const pIncomeCat = await prisma.category.findFirst({ where: { name: 'Nhận từ quỹ', type: 'INCOME' } }) 
          || await prisma.category.create({ data: { name: 'Nhận từ quỹ', type: 'INCOME', userId: request.userId } });

        await prisma.transaction.create({
          data: {
            userId: request.userId,
            walletId: personalWallet.id,
            categoryId: pIncomeCat.id,
            amount: request.amount,
            type: 'INCOME',
            note: `Thu hồi từ quỹ: ${fund.name} (Được duyệt)`,
            transactionDate: new Date()
          }
        });

        await prisma.wallet.update({
          where: { id: personalWallet.id },
          data: { balance: Number(personalWallet.balance) + Number(request.amount) }
        });

        await (prisma as any).fundWithdrawRequest.update({
          where: { id: request.id },
          data: { status: 'APPROVED' }
        });
        
        res.status(200).json({ status: 'success', message: 'Đã duyệt yêu cầu rút tiền thành công!' });
     }
   } catch (error: any) {
     res.status(500).json({ status: 'error', message: error.message });
   }
};

// GET /api/funds/:id/members
export const getFundMembers = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId }
    });
    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Bạn không nằm trong quỹ này.' });
      return;
    }

    const members = await prisma.fundMember.findMany({
       where: { walletId: Number(id) },
       include: { user: { select: { id: true, full_name: true, email: true } } }
    });

    res.status(200).json({ status: 'success', data: members, myRole: membership.role });
  } catch(error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// POST /api/funds/:id/members/:memberId/role
export const updateMemberRole = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id, memberId } = req.params;
    const { role } = req.body; // 'CO_OWNER', 'MEMBER'

    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId, role: 'OWNER' }
    });
    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Chỉ Chủ quỹ mới có quyền thay đổi vai trò.' });
      return;
    }

    const targetMember = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: Number(memberId) }
    });

    if (!targetMember) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy thành viên trong quỹ.' });
      return;
    }

    if (targetMember.role === 'OWNER') {
      res.status(400).json({ status: 'error', message: 'Không thể hạ quyền Owner bằng cách này.' });
      return;
    }

    await prisma.fundMember.update({
      where: { id: targetMember.id },
      data: { role: role === 'CO_OWNER' ? 'CO_OWNER' : 'MEMBER' }
    });

    res.status(200).json({ status: 'success', message: 'Đã thay đổi quyền thành công.' });
  } catch(error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// POST /api/funds/:id/auto-deposit
export const updateAutoDeposit = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;
    const { enabled, amount, cron } = req.body;

    const membership = await prisma.fundMember.findFirst({
      where: { walletId: Number(id), userId: user.userId }
    });
    if (!membership) {
      res.status(403).json({ status: 'error', message: 'Bạn không ở trong quỹ này.' });
      return;
    }

    // validate
    if (enabled && (!amount || !cron)) {
      res.status(400).json({ status: 'error', message: 'Vui lòng cung cấp số tiền và lịch trình.' });
      return;
    }

    await prisma.fundMember.update({
      where: { id: membership.id },
      data: {
         autoDepositEnabled: enabled,
         autoDepositAmount: amount || null,
         autoDepositCron: cron || null
      } as any
    });

    res.status(200).json({ status: 'success', message: 'Cập nhật tự động nạp tiền thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};
