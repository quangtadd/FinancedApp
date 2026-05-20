import { Request, Response } from 'express';
import { PrismaClient } from '@prisma/client';
import { emitToUser } from '../services/socket.service';

const prisma = new PrismaClient();

const formatCurrency = (val: number) =>
  new Intl.NumberFormat('vi-VN', { style: 'currency', currency: 'VND' }).format(val);

// ─────────────────────────────────────────────────────────────
// POST /api/bills  ── Tạo hóa đơn mới và chia tiền tự động
// ─────────────────────────────────────────────────────────────
export const createBill = async (req: Request, res: Response): Promise<void> => {
  try {
    const creatorId = (req as any).user.userId;
    const { name, description, totalAmount, splitMethod, participants } = req.body;

    // --- Validation ---
    if (!name || !totalAmount || !participants || !Array.isArray(participants) || participants.length === 0) {
      res.status(400).json({ status: 'error', message: 'Thiếu thông tin bắt buộc: tên, tổng tiền, danh sách người tham gia!' });
      return;
    }

    const total = Number(totalAmount);
    if (total <= 0) {
      res.status(400).json({ status: 'error', message: 'Tổng tiền phải lớn hơn 0!' });
      return;
    }

    const method: 'EQUAL' | 'EXACT' | 'PERCENTAGE' = splitMethod || 'EQUAL';

    // --- Tính số tiền mỗi người ---
    // participants: [{ email?: string, displayName?: string, amount?: number, percentage?: number }]
    // Creator luôn có trong danh sách (tính phần người tạo ra để trừ đi)
    const creator = await prisma.user.findUnique({ where: { id: creatorId } });
    if (!creator) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy user!' });
      return;
    }

    // Resolve user cho từng participant theo email
    type ResolvedParticipant = {
      displayName: string;
      email: string | null;
      userId: number | null;
      amountOwed: number;
      isCreator: boolean;
    };

    const resolved: ResolvedParticipant[] = [];

    for (const p of participants) {
      const email = p.email?.trim() || null;
      let userId: number | null = null;
      let displayName = p.displayName?.trim() || email || 'Không tên';
      const isCreator = email === creator.email || p.isCreator === true;

      if (email && !isCreator) {
        const found = await prisma.user.findUnique({ where: { email } });
        if (!found) {
          res.status(404).json({
            status: 'error',
            message: `Không tìm thấy người dùng với email: ${email}`,
          });
          return;
        }
        userId = found.id;
        displayName = found.full_name || found.email;
      }

      resolved.push({ displayName, email, userId, amountOwed: 0, isCreator });
    }

    // --- Phân bổ số tiền theo phương thức ---
    if (method === 'EQUAL') {
      const perPerson = Math.floor(total / resolved.length);
      // Số dư do làm tròn → cộng vào người đầu tiên (creator)
      const remainder = total - perPerson * resolved.length;
      resolved.forEach((p, i) => {
        p.amountOwed = i === 0 ? perPerson + remainder : perPerson;
      });
    } else if (method === 'EXACT') {
      let sumCheck = 0;
      resolved.forEach((p, i) => {
        const amt = Number(participants[i]?.amount ?? 0);
        p.amountOwed = amt;
        sumCheck += amt;
      });
      if (Math.abs(sumCheck - total) > 1) {
        res.status(400).json({
          status: 'error',
          message: `Tổng số tiền phân bổ (${formatCurrency(sumCheck)}) không khớp với hóa đơn (${formatCurrency(total)})!`,
        });
        return;
      }
    } else if (method === 'PERCENTAGE') {
      let totalPct = 0;
      resolved.forEach((p, i) => {
        const pct = Number(participants[i]?.percentage ?? 0);
        p.amountOwed = Math.round((pct / 100) * total);
        totalPct += pct;
      });
      if (Math.abs(totalPct - 100) > 0.01) {
        res.status(400).json({ status: 'error', message: 'Tổng tỷ lệ % phải bằng 100%!' });
        return;
      }
    }

    // --- Tạo Bill trong DB ---
    const bill = await prisma.bill.create({
      data: {
        creatorId,
        name,
        description,
        totalAmount: total,
        splitMethod: method,
      },
    });

    // --- Tạo BillParticipant + Debt liên kết cho từng người (không phải creator) ---
    const debtResults: { participantName: string; debtId: number | null }[] = [];

    for (const p of resolved) {
      if (p.isCreator) {
        // Lưu phần của creator vào BillParticipant nhưng không tạo Debt
        await prisma.billParticipant.create({
          data: {
            billId: bill.id,
            userId: creatorId,
            displayName: creator.full_name || creator.email,
            email: creator.email,
            amountOwed: p.amountOwed,
            isPaid: true, // Creator đã trả
            debtId: null,
          },
        });
        continue;
      }

      let debtId: number | null = null;

      if (p.userId) {
        // Người dùng có account → Tạo Linked Debt (cần xác nhận)
        const newDebt = await prisma.$transaction(async (tx) => {
          const lenderDebt = await tx.debt.create({
            data: {
              userId: creatorId,
              type: 'LEND',
              counterpartyName: p.displayName,
              counterpartyId: p.userId,
              totalAmount: p.amountOwed,
              remainingAmount: p.amountOwed,
              description: `[Bill: ${name}] Tiền phần của ${p.displayName}`,
              status: 'WAITING_ACCEPTANCE',
              autoDeductWallet: false,
            },
          });

          const borrowerDebt = await tx.debt.create({
            data: {
              userId: p.userId!,
              type: 'BORROW',
              counterpartyName: creator.full_name || creator.email,
              counterpartyId: creatorId,
              totalAmount: p.amountOwed,
              remainingAmount: p.amountOwed,
              description: `[Bill: ${name}] Phần tiền bạn cần trả`,
              linkedDebtId: lenderDebt.id,
              status: 'WAITING_ACCEPTANCE',
              autoDeductWallet: false,
            },
          });

          await tx.debt.update({
            where: { id: lenderDebt.id },
            data: { linkedDebtId: borrowerDebt.id },
          });

          return borrowerDebt; // Trả về debt của participant (BORROW) để lưu vào BillParticipant
        });

        debtId = newDebt.id;

        // Gửi thông báo real-time + DB notification
        const notif = await prisma.userNotification.create({
          data: {
            userId: p.userId,
            senderId: creatorId,
            message: `${creator.full_name || creator.email} đã tạo hóa đơn "${name}" và chia cho bạn ${formatCurrency(p.amountOwed)}. Vào Sổ nợ để xác nhận!`,
            type: 'DEBT_INVITATION',
            status: 'INFO',
          },
        });
        emitToUser(p.userId, 'new_notification', notif);
      }

      await prisma.billParticipant.create({
        data: {
          billId: bill.id,
          userId: p.userId,
          displayName: p.displayName,
          email: p.email,
          amountOwed: p.amountOwed,
          isPaid: false,
          debtId,
        },
      });

      debtResults.push({ participantName: p.displayName, debtId });
    }

    // Trả về bill kèm participants
    const billWithParticipants = await prisma.bill.findUnique({
      where: { id: bill.id },
      include: { participants: true, creator: { select: { id: true, full_name: true, email: true } } },
    });

    res.status(201).json({
      status: 'success',
      message: `Đã tạo hóa đơn "${name}" và gửi yêu cầu xác nhận tới ${debtResults.filter(d => d.debtId).length} người!`,
      data: billWithParticipants,
    });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ─────────────────────────────────────────────────────────────
// GET /api/bills  ── Lấy danh sách bills của user (tạo hoặc tham gia)
// ─────────────────────────────────────────────────────────────
export const getMyBills = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;

    // Bills mà user tạo
    const createdBills = await prisma.bill.findMany({
      where: { creatorId: userId },
      include: {
        participants: true,
        creator: { select: { id: true, full_name: true, email: true } },
      },
      orderBy: { createdAt: 'desc' },
    });

    // Bills mà user là participant
    const participatingBillIds = await prisma.billParticipant.findMany({
      where: { userId, bill: { creatorId: { not: userId } } },
      select: { billId: true },
    });

    const participatingBills = participatingBillIds.length > 0
      ? await prisma.bill.findMany({
          where: { id: { in: participatingBillIds.map(p => p.billId) } },
          include: {
            participants: true,
            creator: { select: { id: true, full_name: true, email: true } },
          },
          orderBy: { createdAt: 'desc' },
        })
      : [];

    res.status(200).json({
      status: 'success',
      data: { created: createdBills, participating: participatingBills },
    });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ─────────────────────────────────────────────────────────────
// GET /api/bills/:id  ── Chi tiết một bill
// ─────────────────────────────────────────────────────────────
export const getBillDetails = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const billId = Number(req.params.id);

    const bill = await prisma.bill.findUnique({
      where: { id: billId },
      include: {
        participants: {
          include: { user: { select: { id: true, full_name: true, email: true } } },
        },
        creator: { select: { id: true, full_name: true, email: true } },
      },
    });

    if (!bill) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy hóa đơn!' });
      return;
    }

    // Kiểm tra quyền: phải là creator hoặc participant
    const isParticipant = bill.participants.some(p => p.userId === userId);
    if (bill.creatorId !== userId && !isParticipant) {
      res.status(403).json({ status: 'error', message: 'Bạn không có quyền xem hóa đơn này!' });
      return;
    }

    // Thống kê
    const totalOwed = bill.participants
      .filter(p => p.userId !== bill.creatorId)
      .reduce((sum, p) => sum + Number(p.amountOwed), 0);
    const totalPaid = bill.participants
      .filter(p => p.isPaid && p.userId !== bill.creatorId)
      .reduce((sum, p) => sum + Number(p.amountOwed), 0);

    res.status(200).json({
      status: 'success',
      data: { ...bill, summary: { totalOwed, totalPaid, totalRemaining: totalOwed - totalPaid } },
    });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ─────────────────────────────────────────────────────────────
// DELETE /api/bills/:id  ── Xóa hóa đơn (chỉ creator)
// ─────────────────────────────────────────────────────────────
export const deleteBill = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user.userId;
    const billId = Number(req.params.id);

    const bill = await prisma.bill.findUnique({
      where: { id: billId },
      include: {
        participants: {
          where: {
            userId: { not: userId }, // Bỏ qua creator
            debtId: { not: null },   // Chỉ lấy người có khoản nợ liên kết
          },
          select: { debtId: true, displayName: true },
        },
      },
    });

    if (!bill || bill.creatorId !== userId) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy hóa đơn hoặc bạn không có quyền xóa!' });
      return;
    }

    // ── Kiểm tra các khoản nợ liên kết còn đang hoạt động ──
    if (bill.participants.length > 0) {
      const debtIds = bill.participants.map(p => p.debtId!);

      // Lấy debt của creator (LEND) liên kết với bill này
      // Mỗi borrowerDebt có linkedDebtId trỏ về lenderDebt, ta cần check cả 2
      const activeDebts = await prisma.debt.findMany({
        where: {
          OR: [
            { id: { in: debtIds } },                    // Debt của participant (BORROW)
            { linkedDebtId: { in: debtIds } },          // Debt của creator (LEND)
          ],
          status: { in: ['WAITING_ACCEPTANCE', 'PENDING'] }, // Chưa hoàn thành
        },
        select: { id: true, counterpartyName: true, status: true, linkedDebtId: true },
      });

      if (activeDebts.length > 0) {
        const pendingNames = bill.participants
          .filter(p => activeDebts.some(d => d.id === p.debtId || d.linkedDebtId === p.debtId))
          .map(p => p.displayName)
          .join(', ');

        res.status(400).json({
          status: 'error',
          message: `Không thể xóa! Hóa đơn còn ${activeDebts.length} khoản nợ chưa hoàn thành (${pendingNames}). Vui lòng chờ tất cả thanh toán xong.`,
        });
        return;
      }
    }

    // Xóa participants (cascade) rồi xóa bill
    await prisma.bill.delete({ where: { id: billId } });

    res.status(200).json({ status: 'success', message: 'Đã xóa hóa đơn thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};
