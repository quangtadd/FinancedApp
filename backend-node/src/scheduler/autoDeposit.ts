import prisma from '../lib/prisma';

// Helper: ghi log vào bảng system_logs
async function writeLog(level: string, category: string, message: string, userId?: number) {
  try {
    await (prisma as any).systemLog.create({
      data: { level, category, message, userId: userId ?? null }
    });
  } catch (_) { /* không để log lỗi ảnh hưởng flow chính */ }
}

// Hàm kiểm tra xem đã đến lúc auto-deposit chưa và đã chạy trong kỳ này chưa
async function shouldRunAutoDeposit(userId: number, walletId: number, cronString: string, now: Date): Promise<boolean> {
  const currentDay = now.getDate();
  const currentTotalMins = now.getHours() * 60 + now.getMinutes();

  const parts = cronString.split(' ');
  let isEligible = false;
  let startOfPeriod = new Date(now);
  
  if (parts.length === 2) {
    // "DD HH:MM" (Hàng tháng)
    const cronDay = parseInt(parts[0], 10);
    const timeParts = parts[1].split(':');
    const cronTotalMins = parseInt(timeParts[0], 10) * 60 + parseInt(timeParts[1], 10);
    
    if (currentDay > cronDay || (currentDay === cronDay && currentTotalMins >= cronTotalMins)) {
      isEligible = true;
      startOfPeriod.setDate(1); // Kiểm tra từ đầu tháng
      startOfPeriod.setHours(0, 0, 0, 0);
    }
  } else if (parts.length === 1) {
    // "HH:MM" (Hàng ngày)
    const timeParts = parts[0].split(':');
    const cronTotalMins = parseInt(timeParts[0], 10) * 60 + parseInt(timeParts[1], 10);
    if (currentTotalMins >= cronTotalMins) {
      isEligible = true;
      startOfPeriod.setHours(0, 0, 0, 0); // Kiểm tra từ đầu ngày
    }
  }

  if (!isEligible) return false;

  // Kiểm tra lịch sử hệ thống (dựa vào thông báo tự động nạp)
  const alreadyRan = await (prisma.userNotification as any).findFirst({
    where: {
      userId,
      walletId,
      type: 'FUND_ALERT',
      message: { contains: '[Auto-Deposit]' },
      createdAt: { gte: startOfPeriod }
    }
  });

  return !alreadyRan;
}

// Chạy mỗi phút 1 lần
export async function runAutoDepositJob() {
  try {
    const now = new Date();

    // ── QUỸ CHUNG auto-deposit ──
    const autoDeposits = await prisma.fundMember.findMany({
      where: { autoDepositEnabled: true } as any,
      include: { user: true, wallet: true }
    });

    for (const member of autoDeposits) {
      const m = member as any;
      if (!m.autoDepositAmount || !m.autoDepositCron) continue;

      const match = await shouldRunAutoDeposit(m.userId, m.walletId, m.autoDepositCron, now);

      if (match) {
        console.log(`[AUTO-DEPOSIT] Đang thực hiện nạp cho user ${member.userId} vào quỹ ${member.walletId}`);
        const amount = Number(m.autoDepositAmount);

        let personalWallet = await prisma.wallet.findFirst({
          where: { userId: member.userId, type: 'PERSONAL' }
        });
        if (!personalWallet) {
           personalWallet = await prisma.wallet.create({
             data: { userId: member.userId, name: 'Ví Tiền Mặt', balance: 0, type: 'PERSONAL' },
           });
        }



        const expenseCategory = await prisma.category.findFirst({ where: { name: 'Đóng quỹ', type: 'EXPENSE' } }) 
          || await prisma.category.create({ data: { name: 'Đóng quỹ', type: 'EXPENSE' } });
        await prisma.transaction.create({
          data: {
            userId: member.userId,
            walletId: personalWallet.id,
            categoryId: expenseCategory.id,
            amount,
            type: 'EXPENSE',
            note: `Tự động trích vào quỹ: ${member.wallet.name}`,
            transactionDate: now
          }
        });
        await prisma.wallet.update({
          where: { id: personalWallet.id },
          data: { balance: Number(personalWallet.balance) - amount }
        });

        const incomeCategory = await prisma.category.findFirst({ where: { name: 'Đóng quỹ', type: 'INCOME' } }) 
          || await prisma.category.create({ data: { name: 'Đóng quỹ', type: 'INCOME' } });
        await prisma.transaction.create({
           data: {
             userId: member.userId,
             walletId: member.walletId,
             categoryId: incomeCategory.id,
             amount,
             type: 'INCOME',
             note: `Tự động nạp từ user ${member.userId}`,
             transactionDate: now
           }
        });
        const newFundBalance = Number(member.wallet.balance) + amount;
        await prisma.wallet.update({
           where: { id: member.walletId },
           data: { balance: newFundBalance }
        });

        // Push thông báo thành công (có chứa [Auto-Deposit])
        await (prisma.userNotification as any).create({
           data: {
             userId: member.userId,
             walletId: member.walletId,
             message: `[Auto-Deposit] Đã tự động đóng ${amount.toLocaleString('vi-VN')}₫ vào quỹ "${member.wallet.name}".`,
             type: 'FUND_ALERT',
             isRead: false,
             status: 'PENDING',
           }
        });

        console.log(`✅ [AUTO-DEPOSIT] Nạp ${amount} cho user ${member.userId} vào ${member.wallet.name} thành công.`);
        await writeLog('INFO', 'AUTO_DEPOSIT', `Đã tự động nạp ${amount.toLocaleString('vi-VN')}₫ cho user #${member.userId} vào quỹ "${member.wallet.name}"`, member.userId);
      }
    }

    // ── ỐNG HEO auto-deposit ──
    const piggyDeposits = await (prisma.wallet as any).findMany({
      where: { type: 'PIGGY_BANK', autoDepositEnabled: true },
      include: { user: true }
    });

    for (const pig of piggyDeposits) {
      if (!pig.autoDepositAmount || !pig.autoDepositCron) continue;

      const match = await shouldRunAutoDeposit(pig.userId, pig.id, pig.autoDepositCron, now);
      if (!match) continue;

      const amount = Number(pig.autoDepositAmount);
      console.log(`[AUTO-DEPOSIT PIGGY] Đang nạp cho user ${pig.userId} vào ống heo ${pig.id}`);

      let personalWallet = await prisma.wallet.findFirst({
        where: { userId: pig.userId, type: 'PERSONAL' }
      });
      if (!personalWallet) {
        personalWallet = await prisma.wallet.create({
          data: { userId: pig.userId, name: 'Ví Tiền Mặt', balance: 0, type: 'PERSONAL' },
        });
      }



      const expCat = await prisma.category.findFirst({ where: { name: 'Bỏ ống heo', type: 'EXPENSE', userId: pig.userId } })
        || await prisma.category.create({ data: { name: 'Bỏ ống heo', type: 'EXPENSE', userId: pig.userId } });
      await prisma.transaction.create({
        data: { userId: pig.userId, walletId: personalWallet.id, categoryId: expCat.id, amount, type: 'EXPENSE', note: `Tự động bỏ ống heo: ${pig.name}`, transactionDate: now }
      });
      await prisma.wallet.update({ where: { id: personalWallet.id }, data: { balance: Number(personalWallet.balance) - amount } });

      const incCat = await prisma.category.findFirst({ where: { name: 'Góp ống heo', type: 'INCOME', userId: pig.userId } })
        || await prisma.category.create({ data: { name: 'Góp ống heo', type: 'INCOME', userId: pig.userId } });
      const newPigBalance = Number(pig.balance) + amount;
      await prisma.transaction.create({
        data: { userId: pig.userId, walletId: pig.id, categoryId: incCat.id, amount, type: 'INCOME', note: `Tự động bỏ ống heo`, transactionDate: now }
      });
      await (prisma.wallet as any).update({ where: { id: pig.id }, data: { balance: newPigBalance } });

      // Kiểm tra đạt mục tiêu
      const target = pig.targetAmount ? Number(pig.targetAmount) : null;
      if (target && newPigBalance >= target) {
        const already = await (prisma.userNotification as any).findFirst({ where: { walletId: pig.id, type: 'PIGGY_GOAL_REACHED' } });
        if (!already) {
          await (prisma.userNotification as any).create({
            data: {
              userId: pig.userId,
              walletId: pig.id,
              message: `🎉 Chúc mừng! Ống heo "${pig.name}" đã đạt mục tiêu ${target.toLocaleString('vi-VN')}₫! Tuyệt vời!`,
              type: 'PIGGY_GOAL_REACHED',
              isRead: false,
              status: 'PENDING',
            }
          });
        }
      }

      await (prisma.userNotification as any).create({
        data: {
          userId: pig.userId,
          walletId: pig.id,
          message: `[Auto-Deposit] Đã tự động bỏ ${amount.toLocaleString('vi-VN')}₫ vào ống heo "${pig.name}".`,
          type: 'FUND_ALERT',
          isRead: false,
          status: 'PENDING',
        }
      });

      console.log(`✅ [AUTO-DEPOSIT PIGGY] Nạp ${amount} cho user ${pig.userId} vào ${pig.name} thành công.`);
      await writeLog('INFO', 'AUTO_DEPOSIT', `Đã tự động bỏ ${amount.toLocaleString('vi-VN')}₫ vào ống heo "${pig.name}" của user #${pig.userId}`, pig.userId);
    }

  } catch (err) {
    console.error('❌ [AUTO-DEPOSIT JOB] Lỗi:', err);
    await writeLog('ERROR', 'AUTO_DEPOSIT', `Lỗi job auto-deposit: ${(err as any)?.message ?? err}`);
  }
}

export function startAutoDepositScheduler() {
  console.log(`⏰ [AUTO-DEPOSIT] Bộ đếm phút đã khởi động.`);
  // Chạy lần đầu ngay khi khởi động
  runAutoDepositJob();
  
  // Chạy mỗi 60 giây
  setInterval(() => {
    runAutoDepositJob();
  }, 60000);
}
