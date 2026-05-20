import { Request, Response } from 'express';
import { PrismaClient } from '@prisma/client';
import { emitToUser } from '../services/socket.service';

const prisma = new PrismaClient();

// Hàm hỗ trợ để lấy (hoặc tạo) Category mặc định
async function getOrCreateCategory(userId: number, type: 'INCOME' | 'EXPENSE', name: string) {
  let category = await prisma.category.findFirst({
    where: { userId, type, name },
  });
  if (!category) {
    category = await prisma.category.create({
      data: {
        userId,
        type,
        name,
        iconCode: type === 'INCOME' ? 'download' : 'upload',
        colorHex: type === 'INCOME' ? '#4CAF50' : '#F44336',
      },
    });
  }
  return category;
}

// ── GET /api/debts ── Lấy danh sách vay nợ 
export const getDebts = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;

    const debts = await prisma.debt.findMany({
      where: { userId },
      orderBy: { createdAt: 'desc' },
      include: {
        transactions: true, // Bao gồm lịch sử trả nợ
      }
    });

    const lend = debts.filter((d: any) => d.type === 'LEND');
    const borrow = debts.filter((d: any) => d.type === 'BORROW');

    res.status(200).json({
      status: 'success',
      data: { lend, borrow },
    });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── POST /api/debts ── Tạo khoản vay nợ mới
export const createDebt = async (req: Request, res: Response): Promise<void> => {
  try {
    const userPayload = (req as any).user;
    const userId = userPayload.userId;
    const { type, counterpartyName, counterpartyEmail, totalAmount, description, dueDate, deductFromWallet } = req.body;

    if (!type || !['LEND', 'BORROW'].includes(type) || !counterpartyName || !totalAmount) {
      res.status(400).json({ status: 'error', message: 'Thiếu thông tin bắt buộc!' });
      return;
    }

    const amount = Number(totalAmount);
    if (amount <= 0) {
      res.status(400).json({ status: 'error', message: 'Số tiền phải lớn hơn 0!' });
      return;
    }

    // Lấy thông tin user hiện tại (để lấy tên gán cho counterparty)
    const currentUser = await prisma.user.findUnique({ where: { id: userId } });
    if (!currentUser) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy user hiện tại!' });
      return;
    }

    let linkedUserId: number | null = null;
    let counterpartyUser: any = null;

    // Nếu có email, tìm kiếm user kia
    if (counterpartyEmail) {
      counterpartyUser = await prisma.user.findUnique({
        where: { email: counterpartyEmail.trim() },
      });
      if (counterpartyUser) {
        if (counterpartyUser.id === userId) {
           res.status(400).json({ status: 'error', message: 'Không thể vay nợ chính mình!' });
           return;
        }
        linkedUserId = counterpartyUser.id;
      } else {
        res.status(404).json({ status: 'error', message: 'Không tìm thấy người dùng có email này!' });
        return;
      }
    }

    // Kiểm tra số dư ví trước khi tạo Debt (nếu có yêu cầu trừ ví)
    let personalWallet: any = null;
    let linkedPersonalWallet: any = null;

    if (deductFromWallet) {
      personalWallet = await prisma.wallet.findFirst({
        where: { userId, type: 'PERSONAL' },
      });
      if (!personalWallet) {
        res.status(404).json({ status: 'error', message: 'Không tìm thấy ví cá nhân!' });
        return;
      }
      
      // Nếu người tạo là người cho vay, kiểm tra ví người tạo
      if (type === 'LEND' && Number(personalWallet.balance) < amount) {
        res.status(400).json({ status: 'error', message: 'Ví của bạn không đủ tiền để cho vay!' });
        return;
      }

      // Nếu người tạo là người đi vay, và có liên kết, kiểm tra ví của người cho vay (đối tác)
      if (type === 'BORROW' && linkedUserId) {
        linkedPersonalWallet = await prisma.wallet.findFirst({
          where: { userId: linkedUserId, type: 'PERSONAL' },
        });
        if (linkedPersonalWallet && Number(linkedPersonalWallet.balance) < amount) {
          res.status(400).json({ status: 'error', message: 'Ví của đối tác không đủ số dư để cho bạn vay!' });
          return;
        }
      }
    }

    // Bắt đầu Transaction để đảm bảo tính toàn vẹn dữ liệu
    const debtStatus = linkedUserId ? 'WAITING_ACCEPTANCE' : 'PENDING';
    const debt = await prisma.$transaction(async (tx) => {
      // 1. Tạo khoản nợ cho user hiện hành
      const newDebt = await tx.debt.create({
        data: {
          userId,
          type,
          counterpartyName: linkedUserId ? (counterpartyUser?.full_name || counterpartyEmail) : counterpartyName,
          counterpartyId: linkedUserId,
          totalAmount: amount,
          remainingAmount: amount,
          description,
          dueDate: dueDate ? new Date(dueDate) : null,
          status: debtStatus,
          autoDeductWallet: deductFromWallet,
        },
      });

      if (linkedUserId) {
        const mirroredType = type === 'LEND' ? 'BORROW' : 'LEND';
        const mirroredName = currentUser.full_name || currentUser.email;

        const mirroredDebt = await tx.debt.create({
          data: {
            userId: linkedUserId,
            type: mirroredType,
            counterpartyName: mirroredName,
            counterpartyId: userId,
            totalAmount: amount,
            remainingAmount: amount,
            description,
            dueDate: dueDate ? new Date(dueDate) : null,
            status: debtStatus,
            linkedDebtId: newDebt.id, // Liên kết với khoản nợ gốc
            autoDeductWallet: deductFromWallet,
          },
        });

        // Cập nhật lại linkedDebtId cho khoản nợ gốc và return bản ghi đã update
        const updatedDebt = await tx.debt.update({
          where: { id: newDebt.id },
          data: { linkedDebtId: mirroredDebt.id },
        });
        return updatedDebt;
      }

      return newDebt;
    });

    // Nếu KHÔNG có liên kết (nợ tự do), tự động trừ/cộng tiền vào ví cá nhân ngay lập tức
    if (!linkedUserId && deductFromWallet && personalWallet) {
      if (type === 'LEND') {
        const category = await getOrCreateCategory(userId, 'EXPENSE', 'Cho vay');
        await prisma.transaction.create({
          data: {
            userId,
            walletId: personalWallet.id,
            categoryId: category.id,
            amount,
            type: 'EXPENSE',
            note: `Cho ${debt.counterpartyName} vay`,
            transactionDate: new Date(),
            debtId: debt.id,
          },
        });
        await prisma.wallet.update({
          where: { id: personalWallet.id },
          data: { balance: { decrement: amount } },
        });
      } else {
        const category = await getOrCreateCategory(userId, 'INCOME', 'Đi vay');
        await prisma.transaction.create({
          data: {
            userId,
            walletId: personalWallet.id,
            categoryId: category.id,
            amount,
            type: 'INCOME',
            note: `Vay từ ${debt.counterpartyName}`,
            transactionDate: new Date(),
            debtId: debt.id,
          },
        });
        await prisma.wallet.update({
          where: { id: personalWallet.id },
          data: { balance: { increment: amount } },
        });
      }
    }

    // Nếu CÓ liên kết, gửi thông báo yêu cầu chấp nhận
    if (linkedUserId) {
      const formatCurrency = (val: number) => new Intl.NumberFormat('vi-VN', { style: 'currency', currency: 'VND' }).format(val);
      const actionText = type === 'LEND' ? 'cho bạn vay' : 'vay từ bạn';
      const notif = await prisma.userNotification.create({
        data: {
          userId: linkedUserId,
          senderId: userId,
          message: `${currentUser?.full_name || currentUser?.email} vừa tạo yêu cầu ghi nhận ${actionText} số tiền ${formatCurrency(amount)}. Vui lòng vào Sổ nợ để xác nhận!`,
          type: 'DEBT_INVITATION',
          status: 'INFO',
        }
      });
      // 🔔 Real-time: Đẩy thông báo ngay lập tức tới người nhận
      emitToUser(linkedUserId, 'new_notification', notif);
    }

    res.status(201).json({ status: 'success', data: debt, message: linkedUserId ? 'Đã gửi yêu cầu xác nhận tới đối tác!' : 'Đã tạo khoản vay/nợ thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── POST /api/debts/:id/accept ── Chấp nhận khoản nợ liên kết
export const acceptDebt = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const debtId = Number(req.params.id);

    const debt = await prisma.debt.findUnique({ where: { id: debtId } });
    if (!debt || debt.userId !== userId) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy khoản nợ!' });
      return;
    }

    if (debt.status !== 'WAITING_ACCEPTANCE' || !debt.linkedDebtId) {
      res.status(400).json({ status: 'error', message: 'Khoản nợ này không ở trạng thái chờ xác nhận!' });
      return;
    }

    if (debt.id < debt.linkedDebtId) {
      res.status(400).json({ status: 'error', message: 'Bạn là người tạo yêu cầu, không thể tự chấp nhận!' });
      return;
    }

    await prisma.$transaction(async (tx) => {
      // 1. Cập nhật trạng thái thành PENDING cho cả 2
      await tx.debt.update({
        where: { id: debt.id },
        data: { status: 'PENDING' },
      });
      const linkedDebt = await tx.debt.update({
        where: { id: debt.linkedDebtId! },
        data: { status: 'PENDING' },
      });

      // 2. Thực hiện trừ/cộng tiền ví NẾU lúc tạo có yêu cầu
      if (linkedDebt.autoDeductWallet) {
        const creatorId = linkedDebt.userId; // Người tạo là người nắm linkedDebt
        const creatorWallet = await tx.wallet.findFirst({ where: { userId: creatorId, type: 'PERSONAL' } });
        const acceptorWallet = await tx.wallet.findFirst({ where: { userId, type: 'PERSONAL' } });

        if (creatorWallet && acceptorWallet) {
          const amount = Number(debt.totalAmount);
          // linkedDebt.type là type gốc lúc người tạo chọn
          if (linkedDebt.type === 'LEND') {
            // Người tạo cho vay -> Trừ ví người tạo, Cộng ví người nhận
            let catCreator = await tx.category.findFirst({ where: { userId: creatorId, type: 'EXPENSE', name: 'Cho vay' } });
            if (!catCreator) catCreator = await tx.category.create({ data: { userId: creatorId, type: 'EXPENSE', name: 'Cho vay', iconCode: 'upload', colorHex: '#F44336' } });
            await tx.transaction.create({
              data: { userId: creatorId, walletId: creatorWallet.id, categoryId: catCreator.id, amount, type: 'EXPENSE', note: `Cho ${debt.counterpartyName} vay`, transactionDate: new Date(), debtId: linkedDebt.id },
            });
            await tx.wallet.update({ where: { id: creatorWallet.id }, data: { balance: { decrement: amount } } });

            let catAcceptor = await tx.category.findFirst({ where: { userId, type: 'INCOME', name: 'Đi vay' } });
            if (!catAcceptor) catAcceptor = await tx.category.create({ data: { userId, type: 'INCOME', name: 'Đi vay', iconCode: 'download', colorHex: '#4CAF50' } });
            await tx.transaction.create({
              data: { userId, walletId: acceptorWallet.id, categoryId: catAcceptor.id, amount, type: 'INCOME', note: `Vay từ ${linkedDebt.counterpartyName}`, transactionDate: new Date(), debtId: debt.id },
            });
            await tx.wallet.update({ where: { id: acceptorWallet.id }, data: { balance: { increment: amount } } });
          } else {
            // Người tạo đi vay -> Cộng ví người tạo, Trừ ví người nhận
            let catCreator = await tx.category.findFirst({ where: { userId: creatorId, type: 'INCOME', name: 'Đi vay' } });
            if (!catCreator) catCreator = await tx.category.create({ data: { userId: creatorId, type: 'INCOME', name: 'Đi vay', iconCode: 'download', colorHex: '#4CAF50' } });
            await tx.transaction.create({
              data: { userId: creatorId, walletId: creatorWallet.id, categoryId: catCreator.id, amount, type: 'INCOME', note: `Vay từ ${debt.counterpartyName}`, transactionDate: new Date(), debtId: linkedDebt.id },
            });
            await tx.wallet.update({ where: { id: creatorWallet.id }, data: { balance: { increment: amount } } });

            let catAcceptor = await tx.category.findFirst({ where: { userId, type: 'EXPENSE', name: 'Cho vay' } });
            if (!catAcceptor) catAcceptor = await tx.category.create({ data: { userId, type: 'EXPENSE', name: 'Cho vay', iconCode: 'upload', colorHex: '#F44336' } });
            await tx.transaction.create({
              data: { userId, walletId: acceptorWallet.id, categoryId: catAcceptor.id, amount, type: 'EXPENSE', note: `Cho ${linkedDebt.counterpartyName} vay`, transactionDate: new Date(), debtId: debt.id },
            });
            await tx.wallet.update({ where: { id: acceptorWallet.id }, data: { balance: { decrement: amount } } });
          }
        }
      }
    });

    // ── Cập nhật BillParticipant.isPaid nếu đây là debt từ Bill Splitting ──
    // debtId trong BillParticipant là borrowerDebt.id (debt.id của participant)
    await prisma.billParticipant.updateMany({
      where: { debtId: debt.id },
      data: { isPaid: true },
    });

    const currentUser = await prisma.user.findUnique({ where: { id: userId } });
    const acceptNotif = await prisma.userNotification.create({
      data: {
        userId: debt.counterpartyId!,
        senderId: userId,
        message: `${currentUser?.full_name || currentUser?.email} đã CHẤP NHẬN yêu cầu ghi nhận sổ nợ của bạn.`,
        type: 'DEBT_ACCEPTED',
        status: 'INFO',
      }
    });
    // 🔔 Real-time: Đẩy thông báo chấp nhận sổ nợ
    emitToUser(debt.counterpartyId!, 'new_notification', acceptNotif);

    res.status(200).json({ status: 'success', message: 'Đã xác nhận khoản nợ thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── POST /api/debts/:id/reject ── Từ chối khoản nợ liên kết
export const rejectDebt = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const debtId = Number(req.params.id);

    const debt = await prisma.debt.findUnique({ where: { id: debtId } });
    if (!debt || debt.userId !== userId) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy khoản nợ!' });
      return;
    }

    if (debt.status !== 'WAITING_ACCEPTANCE' || !debt.linkedDebtId) {
      res.status(400).json({ status: 'error', message: 'Khoản nợ này không ở trạng thái chờ xác nhận!' });
      return;
    }

    if (debt.id < debt.linkedDebtId) {
      res.status(400).json({ status: 'error', message: 'Bạn là người tạo yêu cầu, không thể tự từ chối!' });
      return;
    }

    await prisma.$transaction(async (tx) => {
      await tx.debt.update({
        where: { id: debt.id },
        data: { status: 'REJECTED' },
      });
      await tx.debt.update({
        where: { id: debt.linkedDebtId! },
        data: { status: 'REJECTED' },
      });
    });

    const currentUser = await prisma.user.findUnique({ where: { id: userId } });
    const rejectNotif = await prisma.userNotification.create({
      data: {
        userId: debt.counterpartyId!,
        senderId: userId,
        message: `${currentUser?.full_name || currentUser?.email} đã TỪ CHỐI yêu cầu ghi nhận sổ nợ của bạn.`,
        type: 'DEBT_REJECTED',
        status: 'INFO',
      }
    });
    // 🔔 Real-time: Đẩy thông báo từ chối
    emitToUser(debt.counterpartyId!, 'new_notification', rejectNotif);

    res.status(200).json({ status: 'success', message: 'Đã từ chối khoản nợ!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── POST /api/debts/:id/repay ── Thêm giao dịch trả nợ
export const repayDebt = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const debtId = Number(req.params.id);
    const { amount, note, addToWallet } = req.body;

    const repayAmount = Number(amount);
    if (repayAmount <= 0) {
      res.status(400).json({ status: 'error', message: 'Số tiền trả phải lớn hơn 0!' });
      return;
    }

    const debt = await prisma.debt.findUnique({ where: { id: debtId } });
    if (!debt || debt.userId !== userId) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy khoản vay/nợ!' });
      return;
    }

    if (debt.status === 'COMPLETED' || Number(debt.remainingAmount) === 0) {
      res.status(400).json({ status: 'error', message: 'Khoản này đã được trả xong!' });
      return;
    }

    // YÊU CẦU: Chủ nợ không thể tự thu nợ nếu là nợ liên kết 2 chiều
    if (debt.type === 'LEND' && debt.linkedDebtId !== null) {
      res.status(400).json({ status: 'error', message: 'Sổ nợ liên kết: Chỉ người mượn mới có quyền bấm trả nợ!' });
      return;
    }

    // Không cho trả vượt quá số nợ
    const actualRepayAmount = Math.min(repayAmount, Number(debt.remainingAmount));

    // NẾU LÀ NỢ LIÊN KẾT: Tạo RepaymentRequest thay vì trừ ngay
    if (debt.linkedDebtId !== null) {
      await prisma.repaymentRequest.create({
        data: {
          debtId: debt.linkedDebtId, // Tạo trên khoản nợ của chủ nợ để chủ nợ duyệt
          amount: actualRepayAmount,
          note: note || `Đề nghị ghi nhận trả nợ ${actualRepayAmount}đ`,
          addToWallet: addToWallet === true,
          status: 'PENDING',
        }
      });

      // Gửi thông báo cho chủ nợ
      const currentUser = await prisma.user.findUnique({ where: { id: userId } });
      const formatCurrency = (val: number) => new Intl.NumberFormat('vi-VN', { style: 'currency', currency: 'VND' }).format(val);
      const repayNotif = await prisma.userNotification.create({
        data: {
          userId: debt.counterpartyId!,
          senderId: userId,
          message: `${currentUser?.full_name || currentUser?.email} vừa gửi yêu cầu ghi nhận thanh toán ${formatCurrency(actualRepayAmount)}. Vui lòng xác nhận!`,
          type: 'DEBT_REPAY_REQUEST',
          status: 'INFO',
        }
      });
      // 🔔 Real-time: Đẩy yêu cầu thanh toán tới chủ nợ
      emitToUser(debt.counterpartyId!, 'new_notification', repayNotif);

      res.status(200).json({ status: 'success', data: debt, message: 'Đã gửi yêu cầu xác nhận thanh toán tới chủ nợ!' });
      return;
    }

    // NẾU LÀ NỢ TỰ DO: Thanh toán ngay lập tức
    const newRemaining = Number(debt.remainingAmount) - actualRepayAmount;
    const newStatus = newRemaining <= 0 ? 'COMPLETED' : 'PENDING';

    const updatedDebt = await prisma.debt.update({
      where: { id: debtId },
      data: {
        remainingAmount: newRemaining,
        status: newStatus,
      },
    });

    // Nếu muốn cộng/trừ lại vào ví chính
    if (addToWallet) {
      const personalWallet = await prisma.wallet.findFirst({
        where: { userId, type: 'PERSONAL' },
      });

      if (personalWallet) {
        if (debt.type === 'LEND') {
          // Thu nợ -> Cộng tiền
          const category = await getOrCreateCategory(userId, 'INCOME', 'Thu nợ');
          await prisma.transaction.create({
            data: { userId, walletId: personalWallet.id, categoryId: category.id, amount: actualRepayAmount, type: 'INCOME', note: note || `Thu nợ từ ${debt.counterpartyName}`, transactionDate: new Date(), debtId: debt.id },
          });
          await prisma.wallet.update({ where: { id: personalWallet.id }, data: { balance: { increment: actualRepayAmount } } });
        } else {
          // Trả nợ -> Trừ tiền
          const category = await getOrCreateCategory(userId, 'EXPENSE', 'Trả nợ');
          await prisma.transaction.create({
            data: { userId, walletId: personalWallet.id, categoryId: category.id, amount: actualRepayAmount, type: 'EXPENSE', note: note || `Trả nợ cho ${debt.counterpartyName}`, transactionDate: new Date(), debtId: debt.id },
          });
          await prisma.wallet.update({ where: { id: personalWallet.id }, data: { balance: { decrement: actualRepayAmount } } });
        }
      }
    }

    res.status(200).json({ status: 'success', data: updatedDebt, message: 'Đã ghi nhận thanh toán!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── POST /api/debts/repayments/:requestId/accept ── Chấp nhận thanh toán
export const acceptRepayment = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const requestId = Number(req.params.requestId);

    const request = await prisma.repaymentRequest.findUnique({ where: { id: requestId }, include: { debt: true } });
    if (!request || request.debt.userId !== userId) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy yêu cầu thanh toán!' });
      return;
    }

    if (request.status !== 'PENDING') {
      res.status(400).json({ status: 'error', message: 'Yêu cầu này không ở trạng thái chờ duyệt!' });
      return;
    }

    const lenderDebt = request.debt;
    const borrowerDebt = await prisma.debt.findFirst({ where: { linkedDebtId: lenderDebt.id } });

    const newRemainingLender = Number(lenderDebt.remainingAmount) - Number(request.amount);
    const newRemainingBorrower = borrowerDebt ? Number(borrowerDebt.remainingAmount) - Number(request.amount) : 0;
    
    const newStatusLender = newRemainingLender <= 0 ? 'COMPLETED' : 'PENDING';
    const newStatusBorrower = newRemainingBorrower <= 0 ? 'COMPLETED' : 'PENDING';

    await prisma.$transaction(async (tx) => {
      // 1. Cập nhật request
      await tx.repaymentRequest.update({ where: { id: requestId }, data: { status: 'ACCEPTED' } });

      // 2. Cập nhật khoản nợ của chủ nợ
      await tx.debt.update({ where: { id: lenderDebt.id }, data: { remainingAmount: newRemainingLender, status: newStatusLender } });

      // 3. Cập nhật khoản nợ của người mượn
      if (borrowerDebt) {
        await tx.debt.update({ where: { id: borrowerDebt.id }, data: { remainingAmount: newRemainingBorrower, status: newStatusBorrower } });
      }

      // 4. Trừ/cộng ví nếu có
      if (request.addToWallet && borrowerDebt) {
        const lenderWallet = await tx.wallet.findFirst({ where: { userId, type: 'PERSONAL' } });
        const borrowerWallet = await tx.wallet.findFirst({ where: { userId: borrowerDebt.userId, type: 'PERSONAL' } });

        const amount = Number(request.amount);

        if (lenderWallet && borrowerWallet) {
          // Chủ nợ thu nợ
          let catLender = await tx.category.findFirst({ where: { userId, type: 'INCOME', name: 'Thu nợ' } });
          if (!catLender) catLender = await tx.category.create({ data: { userId, type: 'INCOME', name: 'Thu nợ', iconCode: 'download', colorHex: '#4CAF50' } });
          await tx.transaction.create({ data: { userId, walletId: lenderWallet.id, categoryId: catLender.id, amount, type: 'INCOME', note: request.note || `Thu nợ`, transactionDate: new Date(), debtId: lenderDebt.id } });
          await tx.wallet.update({ where: { id: lenderWallet.id }, data: { balance: { increment: amount } } });

          // Người mượn trả nợ
          let catBorrower = await tx.category.findFirst({ where: { userId: borrowerDebt.userId, type: 'EXPENSE', name: 'Trả nợ' } });
          if (!catBorrower) catBorrower = await tx.category.create({ data: { userId: borrowerDebt.userId, type: 'EXPENSE', name: 'Trả nợ', iconCode: 'upload', colorHex: '#F44336' } });
          await tx.transaction.create({ data: { userId: borrowerDebt.userId, walletId: borrowerWallet.id, categoryId: catBorrower.id, amount, type: 'EXPENSE', note: request.note || `Trả nợ`, transactionDate: new Date(), debtId: borrowerDebt.id } });
          await tx.wallet.update({ where: { id: borrowerWallet.id }, data: { balance: { decrement: amount } } });
        }
      }
    });

    if (borrowerDebt) {
      const currentUser = await prisma.user.findUnique({ where: { id: userId } });
      const repayAcceptNotif = await prisma.userNotification.create({
        data: {
          userId: borrowerDebt.userId,
          senderId: userId,
          message: `${currentUser?.full_name || currentUser?.email} đã CHẤP NHẬN yêu cầu thanh toán ${request.amount}đ của bạn.`,
          type: 'DEBT_REPAY_ACCEPTED',
          status: 'INFO',
        }
      });
      // 🔔 Real-time: Thông báo chủ nợ đã duyệt thanh toán
      emitToUser(borrowerDebt.userId, 'new_notification', repayAcceptNotif);
    }

    res.status(200).json({ status: 'success', message: 'Đã chấp nhận thanh toán!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── POST /api/debts/repayments/:requestId/reject ── Từ chối thanh toán
export const rejectRepayment = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const requestId = Number(req.params.requestId);

    const request = await prisma.repaymentRequest.findUnique({ where: { id: requestId }, include: { debt: true } });
    if (!request || request.debt.userId !== userId) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy yêu cầu thanh toán!' });
      return;
    }

    if (request.status !== 'PENDING') {
      res.status(400).json({ status: 'error', message: 'Yêu cầu này không ở trạng thái chờ duyệt!' });
      return;
    }

    await prisma.repaymentRequest.update({ where: { id: requestId }, data: { status: 'REJECTED' } });

    const borrowerDebt = await prisma.debt.findFirst({ where: { linkedDebtId: request.debt.id } });
    if (borrowerDebt) {
      const currentUser = await prisma.user.findUnique({ where: { id: userId } });
      const repayRejectNotif = await prisma.userNotification.create({
        data: {
          userId: borrowerDebt.userId,
          senderId: userId,
          message: `${currentUser?.full_name || currentUser?.email} đã TỪ CHỐI yêu cầu thanh toán ${request.amount}đ của bạn.`,
          type: 'DEBT_REPAY_REJECTED',
          status: 'INFO',
        }
      });
      // 🔔 Real-time: Thông báo chủ nợ đã từ chối thanh toán
      emitToUser(borrowerDebt.userId, 'new_notification', repayRejectNotif);
    }

    res.status(200).json({ status: 'success', message: 'Đã từ chối thanh toán!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── POST /api/debts/:id/remind ── Gửi thông báo nhắc nợ
export const remindDebt = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const debtId = Number(req.params.id);

    const debt = await prisma.debt.findUnique({ where: { id: debtId } });
    
    if (!debt || debt.userId !== userId) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy khoản nợ!' });
      return;
    }

    if (debt.type !== 'LEND' || !debt.linkedDebtId || !debt.counterpartyId) {
      res.status(400).json({ status: 'error', message: 'Chỉ có thể nhắc nợ với các khoản nợ cho vay liên kết!' });
      return;
    }

    if (debt.status === 'COMPLETED' || Number(debt.remainingAmount) === 0) {
      res.status(400).json({ status: 'error', message: 'Khoản nợ này đã được thanh toán xong!' });
      return;
    }

    const currentUser = await prisma.user.findUnique({ where: { id: userId } });
    const formatCurrency = (val: number) => new Intl.NumberFormat('vi-VN', { style: 'currency', currency: 'VND' }).format(val);

    const reminderNotif = await prisma.userNotification.create({
      data: {
        userId: debt.counterpartyId,
        senderId: userId,
        message: `${currentUser?.full_name || currentUser?.email} đang nhắc bạn trả khoản nợ ${formatCurrency(Number(debt.remainingAmount))}. Vui lòng thanh toán sớm!`,
        type: 'DEBT_REMINDER',
        status: 'INFO',
      }
    });
    // 🔔 Real-time: Gửi nhắc nợ ngay lập tức
    emitToUser(debt.counterpartyId, 'new_notification', reminderNotif);

    res.status(200).json({ status: 'success', message: 'Đã gửi thông báo nhắc nợ thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── GET /api/debts/:id ── Chi tiết nợ
export const getDebtDetails = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const debtId = Number(req.params.id);

    const debt = await prisma.debt.findUnique({
      where: { id: debtId },
      include: {
        transactions: {
          orderBy: { transactionDate: 'desc' },
          include: { wallet: true },
        },
      },
    });

    if (!debt || debt.userId !== userId) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy khoản vay/nợ!' });
      return;
    }

    // Fetch repayment requests cho cả 2 khoản nợ (nếu có liên kết)
    const repaymentRequests = await prisma.repaymentRequest.findMany({
      where: {
        OR: [
          { debtId: debtId },
          { debtId: debt.linkedDebtId ?? -1 },
        ],
      },
      orderBy: { createdAt: 'desc' },
    });

    const data = { ...debt, repaymentRequests };

    res.status(200).json({ status: 'success', data });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── DELETE /api/debts/:id ── Xóa khoản nợ
export const deleteDebt = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const debtId = Number(req.params.id);

    const debt = await prisma.debt.findUnique({ where: { id: debtId } });
    if (!debt || debt.userId !== userId) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy!' });
      return;
    }

    if (Number(debt.remainingAmount) > 0 && debt.status !== 'REJECTED') {
        res.status(400).json({ status: 'error', message: 'Chỉ có thể xóa khoản nợ khi đã thanh toán xong (hoặc bị từ chối)!' });
        return;
    }

    await prisma.$transaction(async (tx) => {
      // Xoá giao dịch lịch sử trước
      await tx.transaction.deleteMany({
        where: { debtId: debtId },
      });

      // Nếu có khoản nợ đối ứng, cũng xóa luôn
      if (debt.linkedDebtId) {
        await tx.transaction.deleteMany({
          where: { debtId: debt.linkedDebtId },
        });
        await tx.debt.delete({
          where: { id: debt.linkedDebtId },
        });
      }

      // Xóa khoản nợ gốc
      await tx.debt.delete({
        where: { id: debtId },
      });
    });

    res.status(200).json({ status: 'success', message: 'Đã xóa khoản vay/nợ thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};
