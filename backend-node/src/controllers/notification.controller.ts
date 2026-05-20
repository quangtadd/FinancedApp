import { Request, Response } from 'express';
import { PrismaClient } from '@prisma/client';

const prisma = new PrismaClient();

// Get My Notifications
export const getMyNotifications = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const notifications = await prisma.userNotification.findMany({
      where: { userId: user.userId },
      orderBy: { createdAt: 'desc' }
    });
    res.status(200).json({ status: 'success', data: notifications });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Accept Fund Invitation
export const acceptInvitation = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { id } = req.params;

    const notif = await prisma.userNotification.findFirst({
      where: { id: Number(id), userId: user.userId, status: 'PENDING' }
    });

    if (!notif || notif.type !== 'FUND_INVITATION' || !notif.walletId) {
      res.status(404).json({ status: 'error', message: 'Lời mời không hợp lệ hoặc đã được xử lý.' });
      return;
    }

    // Add user to the Fund
    await prisma.fundMember.create({
      data: {
        userId: user.userId,
        walletId: notif.walletId,
        // @ts-ignore
        role: 'MEMBER'
      }
    });

    // Update notification status
    await prisma.userNotification.update({
      where: { id: notif.id },
      data: { status: 'ACCEPTED', isRead: true }
    });

    res.status(200).json({ status: 'success', message: 'Bạn đã tham gia quỹ thành công!' });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// Mark as Read
export const markNotificationAsRead = async (req: Request, res: Response): Promise<void> => {
    try {
        const user = (req as any).user;
        const { id } = req.params;

        await prisma.userNotification.update({
            where: { id: Number(id), userId: user.userId },
            data: { isRead: true }
        });
        
        res.status(200).json({ status: 'success' });
    } catch(err: any) {
        res.status(500).json({ status: 'error' });
    }
}
