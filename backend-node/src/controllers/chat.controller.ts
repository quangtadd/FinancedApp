import { Request, Response } from 'express';
import { PrismaClient } from '@prisma/client';
import { GoogleGenerativeAI, Content } from '@google/generative-ai';

const prisma = new PrismaClient();

// In-memory conversation store: { userId: Content[] }
// Content[] là định dạng history của Gemini SDK
const conversationStore: Record<number, Content[]> = {};
const MAX_HISTORY_TURNS = 10; // Giữ tối đa 10 lượt hỏi-đáp (20 tin nhắn)

const fmt = (n: number) => n.toLocaleString('vi-VN');
const removeAccents = (str: string): string =>
  str
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/Đ/g, 'D')
    .toLowerCase();

// ────────────────────────────────────────────────────────────
// Rule-based fallback (nâng cấp)
// ────────────────────────────────────────────────────────────
function buildSmartReply(
  msg: string,
  userName: string,
  totalBalance: number,
  incomeThisMonth: number,
  expenseThisMonth: number,
  recentTransactions: string,
  topExpenseCategory: string,
  savingsRate: number,
  piggyBankBalance: number,
  fundBalance: number,
  monthlyTrend: string
): string {
  const m = removeAccents(msg);

  if (/^(chao|hello|hi|xin chao|hey)\b/.test(m)) {
    return `Xin chào ${userName}! 👋 Mình là **FinBot**, trợ lý tài chính AI của bạn.\n\n` +
      `📊 **Tổng quan tháng này:**\n` +
      `• 💰 Số dư ví chính: **${fmt(totalBalance)}đ**\n` +
      `• 📈 Thu: **+${fmt(incomeThisMonth)}đ** | 📉 Chi: **-${fmt(expenseThisMonth)}đ**\n` +
      `• 🐷 Lợn đất: **${fmt(piggyBankBalance)}đ** | 🤝 Quỹ: **${fmt(fundBalance)}đ**\n\n` +
      `Bạn cần mình giúp gì hôm nay?`;
  }

  if (m.includes('so du') || m.includes('con bao nhieu') || m.includes('vi') || m.includes('bao nhieu tien')) {
    return `💰 **Số dư ví chính:** ${fmt(totalBalance)}đ\n🐷 **Lợn đất:** ${fmt(piggyBankBalance)}đ\n🤝 **Quỹ chung:** ${fmt(fundBalance)}đ\n\n` +
      (totalBalance < 500000 ? '⚠️ Số dư ví chính đang thấp, cần chú ý!' : '✅ Tài chính đang ổn định.');
  }

  if (m.includes('xu huong') || m.includes('6 thang') || m.includes('lich su thang') || m.includes('thong ke')) {
    return `📈 **Xu hướng thu chi 6 tháng gần đây:**\n${monthlyTrend}`;
  }

  if (m.includes('tiet kiem') || m.includes('save') || m.includes('lon dat') || m.includes('heo dat')) {
    return `🐷 **Lợn đất tiết kiệm:** ${fmt(piggyBankBalance)}đ\n` +
      `📊 Tỷ lệ tiết kiệm tháng này: **${savingsRate >= 0 ? savingsRate.toFixed(1) + '%' : 'Chưa xác định'}**\n\n` +
      (savingsRate >= 20 ? '🌟 Bạn đang tiết kiệm tốt!' : '💡 Cố gắng tiết kiệm ít nhất 20% thu nhập mỗi tháng nhé!');
  }

  if (m.includes('quy') || m.includes('nhom') || m.includes('chung')) {
    return `🤝 **Số dư quỹ chung:** ${fmt(fundBalance)}đ\n\nQuỹ chung giúp bạn cùng gia đình/bạn bè quản lý chi tiêu minh bạch hơn.`;
  }

  if (m.includes('ngan sach') || m.includes('budget') || m.includes('ke hoach')) {
    if (incomeThisMonth > 0) {
      return `📋 **Gợi ý ngân sách 50/30/20** cho thu nhập ${fmt(incomeThisMonth)}đ:\n` +
        `• 🏠 Thiết yếu (50%): **${fmt(incomeThisMonth * 0.5)}đ**\n` +
        `• 🎉 Mong muốn (30%): **${fmt(incomeThisMonth * 0.3)}đ**\n` +
        `• 💰 Tiết kiệm (20%): **${fmt(incomeThisMonth * 0.2)}đ**`;
    }
    return 'Hãy ghi lại thu nhập tháng này để mình tính ngân sách phù hợp cho bạn!';
  }

  if (m.includes('giao dich') || m.includes('lich su') || m.includes('gan day')) {
    return `📋 **Giao dịch gần nhất:**\n${recentTransactions}`;
  }

  if (m.includes('loi khuyen') || m.includes('tu van') || m.includes('giup') || m.includes('nen lam gi')) {
    const tips: string[] = [];
    if (expenseThisMonth > incomeThisMonth) tips.push('⚠️ Chi tiêu đang vượt thu nhập – cần cắt giảm ngay');
    if (savingsRate < 20 && incomeThisMonth > 0) tips.push('💡 Đặt mục tiêu tiết kiệm ít nhất **20%** thu nhập');
    if (totalBalance < 1000000) tips.push('💳 Duy trì quỹ dự phòng ít nhất **3 tháng** chi phí');
    if (piggyBankBalance === 0) tips.push('🐷 Hãy lập **lợn đất** để tự động tích lũy hàng tháng');
    tips.push('📊 Ghi chép đầy đủ mọi giao dịch để theo dõi chính xác');
    return `💡 **Lời khuyên tài chính cho ${userName}:**\n${tips.map(t => `• ${t}`).join('\n')}`;
  }

  const diff = incomeThisMonth - expenseThisMonth;
  return `Xin chào **${userName}**! Đây là tổng quan tài chính của bạn:\n\n` +
    `💰 Ví chính: **${fmt(totalBalance)}đ** | 🐷 Lợn đất: **${fmt(piggyBankBalance)}đ** | 🤝 Quỹ: **${fmt(fundBalance)}đ**\n` +
    `📈 Thu tháng này: **+${fmt(incomeThisMonth)}đ** | 📉 Chi: **-${fmt(expenseThisMonth)}đ**\n` +
    `${diff >= 0 ? `✅ Dư: **+${fmt(diff)}đ**` : `⚠️ Thâm hụt: **-${fmt(Math.abs(diff))}đ**`}\n\n` +
    `Bạn có thể hỏi mình về: _số dư, lợn đất, quỹ, thu nhập, chi tiêu, lời khuyên, ngân sách, xu hướng 6 tháng..._`;
}

// ────────────────────────────────────────────────────────────
// Main handler
// ────────────────────────────────────────────────────────────
export const handleChat = async (req: Request, res: Response): Promise<void> => {
  try {
    const { message } = req.body;
    const userPayload = (req as any).user;

    if (!message) {
      res.status(400).json({ status: 'error', message: 'Nội dung tin nhắn không được rỗng!' });
      return;
    }

    const userId = userPayload.userId;
    const now = new Date();
    const firstDayOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);

    // ── Lấy dữ liệu user đầy đủ: ví, giao dịch, lợn đất, quỹ ──
    const user = await prisma.user.findUnique({
      where: { id: userId },
      include: {
        wallets: {
          include: {
            members: true,
          }
        },
        transactions: {
          where: { transactionDate: { gte: firstDayOfMonth } },
          include: { category: true },
          orderBy: { transactionDate: 'desc' },
        },
      },
    });

    if (!user) {
      res.status(404).json({ status: 'error', message: 'Không tìm thấy người dùng' });
      return;
    }

    // Phân loại ví
    const personalWallet = user.wallets.find((w: any) => w.type === 'PERSONAL');
    const piggyBanks = user.wallets.filter((w: any) => w.type === 'PIGGY_BANK');
    const funds = user.wallets.filter((w: any) => w.type === 'FUND');

    const totalBalance = personalWallet ? Number(personalWallet.balance) : 0;
    const piggyBankBalance = piggyBanks.reduce((s: number, w: any) => s + Number(w.balance), 0);
    const fundBalance = funds.reduce((s: number, w: any) => s + Number(w.balance), 0);

    // Giao dịch ví cá nhân tháng này
    const personalTxs = personalWallet
      ? user.transactions.filter((t: any) => t.walletId === personalWallet.id)
      : [];

    const incomeThisMonth = personalTxs
      .filter((t: any) => t.type === 'INCOME')
      .reduce((acc: number, t: any) => acc + Number(t.amount), 0);
    const expenseThisMonth = personalTxs
      .filter((t: any) => t.type === 'EXPENSE')
      .reduce((acc: number, t: any) => acc + Number(t.amount), 0);

    const savingsRate = incomeThisMonth > 0
      ? ((incomeThisMonth - expenseThisMonth) / incomeThisMonth) * 100
      : -1;

    // Top danh mục chi
    const catMap: Record<string, number> = {};
    personalTxs.filter((t: any) => t.type === 'EXPENSE').forEach((t: any) => {
      const name = t.category?.name || 'Khác';
      catMap[name] = (catMap[name] || 0) + Number(t.amount);
    });
    const topExpenseCategory = Object.entries(catMap).sort((a, b) => b[1] - a[1])[0]?.[0] || '';

    const recentTransactions = personalTxs.slice(0, 5).map((t: any) =>
      `• ${new Date(t.transactionDate).toLocaleDateString('vi-VN')}: ${t.type === 'INCOME' ? '+' : '-'}${Number(t.amount).toLocaleString('vi-VN')}đ (${t.category?.name || 'Khác'})${t.note ? ' – ' + t.note : ''}`
    ).join('\n') || '_Chưa có giao dịch nào trong tháng_';

    // Xu hướng 6 tháng
    const monthlyTrendArr: string[] = [];
    for (let i = 5; i >= 0; i--) {
      const mStart = new Date(now.getFullYear(), now.getMonth() - i, 1);
      const mEnd = new Date(now.getFullYear(), now.getMonth() - i + 1, 0, 23, 59, 59);
      const txs = await prisma.transaction.findMany({
        where: {
          userId,
          walletId: personalWallet?.id ?? -1,
          transactionDate: { gte: mStart, lte: mEnd }
        }
      });
      const inc = txs.filter(t => t.type === 'INCOME').reduce((s, t) => s + Number(t.amount), 0);
      const exp = txs.filter(t => t.type === 'EXPENSE').reduce((s, t) => s + Number(t.amount), 0);
      monthlyTrendArr.push(`• ${mStart.getMonth() + 1}/${mStart.getFullYear()}: Thu +${fmt(inc)}đ, Chi -${fmt(exp)}đ`);
    }
    const monthlyTrend = monthlyTrendArr.join('\n');

    // ── Load thêm dữ liệu ngân sách ──
    const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);
    const endOfMonth = new Date(now.getFullYear(), now.getMonth() + 1, 0, 23, 59, 59);
    const budgets = await prisma.budget.findMany({
      where: { userId },
      include: { category: true },
    });
    const budgetSummary = await Promise.all(budgets.map(async (b) => {
      const spent = await prisma.transaction.aggregate({
        where: {
          userId, walletId: personalWallet?.id, categoryId: b.categoryId,
          type: 'EXPENSE', transactionDate: { gte: startOfMonth, lte: endOfMonth }
        },
        _sum: { amount: true }
      });
      const spentAmt = Number(spent._sum.amount || 0);
      const budgetAmt = Number(b.amount);
      const pct = budgetAmt > 0 ? Math.round((spentAmt / budgetAmt) * 100) : 0;
      const status = spentAmt > budgetAmt ? '🔴 VƯỢT' : pct >= 80 ? '🟡 GẦN HẾT' : '🟢 OK';
      return `• ${b.category.name}: đã chi ${fmt(spentAmt)}đ / hạn mức ${fmt(budgetAmt)}đ (${pct}%) ${status}`;
    }));
    const budgetInfo = budgetSummary.length > 0
      ? budgetSummary.join('\n')
      : '• Chưa đặt ngân sách nào';

    // ── Danh sách ví chi tiết ──
    const piggyBankDetail = piggyBanks.length > 0
      ? piggyBanks.map((w: any) => `  • ${w.name}: ${fmt(Number(w.balance))}đ${w.targetAmount ? ` / mục tiêu ${fmt(Number(w.targetAmount))}đ` : ''}`).join('\n')
      : '  • Chưa có lợn đất nào';
    const fundDetail = funds.length > 0
      ? funds.map((w: any) => `  • ${w.name}: ${fmt(Number(w.balance))}đ (${w.members?.length ?? 0} thành viên)${w.targetAmount ? ` / mục tiêu ${fmt(Number(w.targetAmount))}đ` : ''}`).join('\n')
      : '  • Chưa có quỹ chung nào';

    const userName = user.full_name || user.email;

    // ── System prompt toàn diện ──
    const systemContext = `Bạn là **FinBot** – trợ lý tài chính AI thông minh của ứng dụng **FinanceApp**.
Bạn có thể: (1) tư vấn tài chính cá nhân dựa trên dữ liệu thực, (2) hướng dẫn cách sử dụng từng tính năng của app, (3) phân tích thu chi và đưa ra lời khuyên.
Luôn dùng tiếng Việt, emoji phù hợp, định dạng Markdown. Trả lời rõ ràng, ngắn gọn nhưng đủ thông tin.

═══════════════════════════════════
📱 HƯỚNG DẪN SỬ DỤNG APP FINANCEAPP
═══════════════════════════════════

**1. 🏠 Trang chủ (Dashboard)**
- Xem tổng số dư ví cá nhân, tổng thu/chi tháng này
- Nhấn nút **"+"** (góc phải dưới) để thêm giao dịch mới
- Vuốt xuống để làm mới dữ liệu (pull to refresh)
- Nhấn vào một giao dịch để xem chi tiết hoặc xóa (trong vòng 24h)
- Lọc giao dịch theo: Hôm nay / Tuần này / Tháng này / Chọn ngày cụ thể

**2. 📊 Thêm giao dịch**
- Bấm nút "+" → chọn loại Thu/Chi → chọn danh mục → nhập số tiền → chọn ngày → nhập ghi chú (tuỳ chọn) → bấm Lưu
- Giao dịch sẽ tự động cập nhật số dư ví

**3. 📈 Biểu đồ & Thống kê (Tab Biểu đồ)**
- Xem biểu đồ tròn phân tích chi tiêu theo danh mục
- Biểu đồ cột so sánh thu/chi tháng này vs tháng trước
- Biểu đồ xu hướng 6 tháng gần nhất

**4. 🤝 Quỹ chung (Tab Quỹ)**
- Tạo quỹ mới: Nhấn "Tạo quỹ mới" → đặt tên và mục tiêu (tuỳ chọn)
- Mời thành viên: Vào chi tiết quỹ → nhấn "Sao chép mã mời" → gửi mã cho người khác
- Tham gia quỹ: Nhấn "Tham gia bằng mã mời" → nhập mã
- Nạp tiền vào quỹ: Vào chi tiết quỹ → nhấn "Nạp tiền"
- Rút tiền từ quỹ: Gửi yêu cầu rút → chờ Owner/Co-owner duyệt
- Cài đặt tự động nạp: Có thể cài lịch nạp tiền định kỳ vào quỹ

**5. 🐷 Lợn đất tiết kiệm (Tab Quỹ → phần Lợn đất)**
- Tạo lợn đất: Nhấn "Tạo ống heo mới" → đặt tên
- Đặt mục tiêu tiết kiệm: Vào chi tiết → nhấn "Đặt mục tiêu"
- Nạp tiền vào heo: Nhấn "Nạp tiền" → nhập số tiền
- Rút tiền: Nhấn "Rút tiền" (sẽ trừ từ heo về ví cá nhân)
- Tự động tiết kiệm: Cài lịch tự động chuyển tiền định kỳ vào heo

**6. 📋 Ngân sách (Tab Ngân sách)**
- Đặt hạn mức chi tiêu cho từng danh mục trong tháng
- App sẽ cảnh báo khi đạt 80% hoặc vượt hạn mức
- Xem % đã dùng của từng ngân sách theo màu (Xanh/Vàng/Đỏ)

**7. 🔔 Thông báo**
- Nhấn icon chuông ở thanh trên để xem tất cả thông báo
- Các loại: Lời mời quỹ, Yêu cầu rút tiền, Cảnh báo ngân sách, Nhắc nhở, Mục tiêu đạt được

**8. 👤 Cá nhân & Cài đặt**
- Nhấn icon menu → "Cá nhân" để chỉnh thông tin cá nhân
- Bật/tắt Dark Mode trong màn hình Cá nhân
- Đổi mật khẩu, tên hiển thị

**9. 🤖 Trò chuyện với FinBot (AI)**
- Nhấn icon menu → "Trợ lý AI" để mở chat
- Có thể hỏi về số dư, lời khuyên, ngân sách, cách dùng app
- FinBot nhớ lịch sử trò chuyện trong phiên làm việc
- Nhấn icon thùng rác để xóa lịch sử và bắt đầu cuộc trò chuyện mới

═══════════════════════════════════
📊 DỮ LIỆU TÀI CHÍNH THỰC CỦA NGƯỜI DÙNG
═══════════════════════════════════

**👤 Người dùng:** ${userName}
**📅 Tháng ${now.getMonth() + 1}/${now.getFullYear()}**

**💼 Ví cá nhân:**
• Số dư: **${fmt(totalBalance)} VND**
• Thu nhập tháng này: **+${fmt(incomeThisMonth)} VND**
• Chi tiêu tháng này: **-${fmt(expenseThisMonth)} VND**
• Tỷ lệ tiết kiệm: **${savingsRate >= 0 ? savingsRate.toFixed(1) + '%' : 'Chưa xác định'}**
• Danh mục chi nhiều nhất: **${topExpenseCategory || 'Chưa có dữ liệu'}**

**🐷 Lợn đất (${piggyBanks.length} heo) – Tổng: ${fmt(piggyBankBalance)} VND:**
${piggyBankDetail}

**🤝 Quỹ chung (${funds.length} quỹ) – Tổng: ${fmt(fundBalance)} VND:**
${fundDetail}

**📋 Ngân sách tháng này:**
${budgetInfo}

**📝 Giao dịch gần đây:**
${recentTransactions}

**📈 Xu hướng 6 tháng:**
${monthlyTrend}

═══════════════════════════════════
Luôn dựa vào số liệu thực trên để tư vấn. Khi người dùng hỏi cách dùng tính năng nào, hãy hướng dẫn cụ thể từng bước.`;


    // ── Khởi tạo/lấy lịch sử hội thoại của user ──
    if (!conversationStore[userId]) {
      conversationStore[userId] = [];
    }
    const history = conversationStore[userId];

    // ── Thử Gemini AI với multi-turn chat ──
    const apiKey = process.env.GEMINI_API_KEY;
    if (apiKey) {
      try {
        const genAI = new GoogleGenerativeAI(apiKey);
        // Chỉ dùng gemini-2.5-flash
        const modelNames = ['gemini-2.5-flash'];
        const sleep = (ms: number) => new Promise(r => setTimeout(r, ms));

        // Hàm gọi với timeout
        const withTimeout = <T>(promise: Promise<T>, ms: number): Promise<T> =>
          Promise.race([
            promise,
            new Promise<T>((_, reject) =>
              setTimeout(() => reject(new Error('TIMEOUT')), ms)
            ),
          ]);

        for (const modelName of modelNames) {
          try {
            const model = genAI.getGenerativeModel({
              model: modelName,
              systemInstruction: systemContext,
            });

            // Bắt đầu chat session với lịch sử đã lưu (truyền bản copy để SDK không làm thay đổi mảng gốc)
            const chat = model.startChat({ history: [...history] });

            // Timeout 15 giây mỗi model
            const result = await withTimeout(chat.sendMessage(message), 15000);
            const reply = result.response.text();

            if (reply) {
              // Lấy history đã cập nhật từ SDK (bao gồm lượt vừa hỏi-đáp, không bị trùng)
              const updatedHistory = await chat.getHistory();

              // Giới hạn tối đa MAX_HISTORY_TURNS lượt
              const limited = updatedHistory.length > MAX_HISTORY_TURNS * 2
                ? updatedHistory.slice(-MAX_HISTORY_TURNS * 2)
                : updatedHistory;

              conversationStore[userId] = limited;

              console.log(`✅ Gemini [${modelName}] replied (history: ${limited.length / 2} turns)`);
              res.status(200).json({ status: 'success', data: { reply } });
              return;
            }
          } catch (modelErr: any) {
            const errMsg = modelErr.message || '';
            const isRateLimit = errMsg.includes('429') || errMsg.includes('quota') || errMsg.includes('RESOURCE_EXHAUSTED');
            const isTimeout = errMsg === 'TIMEOUT';
            const isUnavailable = errMsg.includes('503') || errMsg.includes('overloaded') || errMsg.includes('unavailable');

            if (isRateLimit) {
              console.warn(`⏳ Rate limited on ${modelName}, waiting 3s then trying next...`);
              await sleep(3000);
            } else if (isTimeout) {
              console.warn(`⏱️ Timeout on ${modelName}, trying next...`);
            } else if (isUnavailable) {
              console.warn(`🔄 ${modelName} overloaded, trying next...`);
              await sleep(1000);
            } else {
              console.warn(`⚠️ Model ${modelName} failed:`, errMsg.substring(0, 120));
            }
          }
        }
      } catch (aiErr: any) {
        console.error('Gemini init error:', aiErr.message?.substring(0, 100));
      }
    }

    // ── Smart rule-based fallback ──
    const reply = buildSmartReply(
      message, userName, totalBalance,
      incomeThisMonth, expenseThisMonth,
      recentTransactions, topExpenseCategory, savingsRate,
      piggyBankBalance, fundBalance, monthlyTrend
    );
    res.status(200).json({ status: 'success', data: { reply } });

  } catch (error: any) {
    console.error('Chat error:', error);
    res.status(500).json({ status: 'error', message: error.message });
  }
};

// ── Endpoint xóa lịch sử chat của user ──
export const clearHistory = async (req: Request, res: Response): Promise<void> => {
  const userId = (req as any).user?.userId;
  if (userId && conversationStore[userId]) {
    delete conversationStore[userId];
  }
  res.status(200).json({ status: 'success', message: 'Lịch sử chat đã được xóa.' });
};

// ── Endpoint lấy lịch sử chat hiện tại ──
export const getHistory = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user?.userId;
    const history = userId && conversationStore[userId] ? conversationStore[userId] : [];
    res.status(200).json({ status: 'success', data: history });
  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};
