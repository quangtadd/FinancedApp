import { PrismaClient } from '@prisma/client';

const prisma = new PrismaClient();

// Chạy mỗi giờ (hoặc phút) để kiểm tra nhắc nhở
// Tạo thông báo nhắc nhở cho tất cả ví có reminderEnabled = true
export async function runDailyReminderJob() {
  try {
    const walletsWithReminder = await prisma.wallet.findMany({
      where: { reminderEnabled: true } as any,
      include: { user: true }
    });

    const now = new Date();
    // Bắt đầu chỉ nhắc nhở từ 8h sáng trở đi
    if (now.getHours() < 8) return;

    const startOfDay = new Date(now);
    startOfDay.setHours(0, 0, 0, 0);

    for (const wallet of walletsWithReminder) {
      const walletAny = wallet as any;
      
      // Kiểm tra xem hôm nay đã gửi nhắc nhở cho ví này chưa (để tránh gửi trùng lặp nếu restart server)
      const alreadySent = await (prisma.userNotification as any).findFirst({
        where: {
          walletId: walletAny.id,
          type: 'REMINDER',
          createdAt: { gte: startOfDay }
        }
      });

      if (alreadySent) continue;

      const type = walletAny.type;
      const name = walletAny.name;
      const amount = walletAny.reminderAmount ? Number(walletAny.reminderAmount) : null;
      const label = type === 'PIGGY_BANK' ? 'ống heo' : 'quỹ';
      const amountStr = amount
        ? amount.toLocaleString('vi-VN') + '₫'
        : 'một khoản';

      const message = `⏰ Nhắc nhở hôm nay: Bỏ ${amountStr} vào ${label} "${name}"!`;

      // Tạo thông báo cho chủ sở hữu
      await (prisma.userNotification as any).create({
        data: {
          userId: walletAny.userId,
          walletId: walletAny.id,
          message,
          type: 'REMINDER',
          isRead: false,
          status: 'PENDING',
        }
      });
      console.log(`✅ [REMINDER JOB] Đã gửi nhắc nhở cho ${name}.`);
    }
  } catch (err) {
    console.error('❌ [REMINDER JOB] Lỗi:', err);
  }
}

// Hàm lên lịch (gọi từ index.ts)
export function startReminderScheduler() {
  console.log(`⏰ [REMINDER] Service started. Checking every 5 minutes.`);
  // Kiểm tra ngay khi khởi động
  runDailyReminderJob();
  
  // Lặp lại mỗi 5 phút để dự phòng
  setInterval(runDailyReminderJob, 5 * 60 * 1000);
}
