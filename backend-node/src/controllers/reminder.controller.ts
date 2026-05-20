import { Request, Response } from 'express';
import { PrismaClient } from '@prisma/client';

const prisma = new PrismaClient();

// Kiểm tra xem user có quyền truy cập wallet không
// - PIGGY_BANK / PERSONAL: user phải là chủ sở hữu
// - FUND: user là chủ sở hữu HOẶC là thành viên của quỹ
async function canAccessWallet(userId: number, walletId: number): Promise<boolean> {
  const wallet = await prisma.wallet.findUnique({ where: { id: walletId } });
  if (!wallet) return false;

  // Chủ sở hữu luôn có quyền
  if (wallet.userId === userId) return true;

  // Thành viên Quỹ cũng có quyền đặt nhắc nhở
  if ((wallet.type as string) === 'FUND') {
    const member = await prisma.fundMember.findFirst({
      where: { walletId, userId }
    });
    return member !== null;
  }

  return false;
}

// GET /api/reminders/:id - Lấy thông tin nhắc nhở của một Wallet
export const getReminder = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    const hasAccess = await canAccessWallet(user.userId, Number(id));
    if (!hasAccess) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy ví hoặc bạn không có quyền truy cập.' });
      return;
    }

    const wallet = await (prisma.wallet as any).findUnique({
      where: { id: Number(id) },
      select: { id: true, name: true, reminderEnabled: true, reminderAmount: true }
    });

    res.status(200).json({ status: 'success', data: wallet });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// PUT /api/reminders/:id - Cập nhật cài đặt nhắc nhở cho Wallet (quỹ hoặc ống heo)
export const setReminder = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;
    const { reminderEnabled, reminderAmount } = req.body;

    const hasAccess = await canAccessWallet(user.userId, Number(id));
    if (!hasAccess) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy ví hoặc bạn không có quyền truy cập.' });
      return;
    }

    const updated = await (prisma.wallet as any).update({
      where: { id: Number(id) },
      data: {
        reminderEnabled: Boolean(reminderEnabled),
        reminderAmount: reminderAmount ? Number(reminderAmount) : null,
      }
    });

    res.status(200).json({
      status: 'success',
      data: { reminderEnabled: updated.reminderEnabled, reminderAmount: updated.reminderAmount },
      message: reminderEnabled ? 'Đã bật nhắc nhở!' : 'Đã tắt nhắc nhở.',
    });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};
