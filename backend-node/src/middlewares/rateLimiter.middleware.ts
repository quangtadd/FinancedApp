import rateLimit from 'express-rate-limit';

// ─── 1. GLOBAL LIMITER: Toàn bộ API ──────────────────────────────────────────
// Chặn nếu 1 IP gọi quá 200 requests trong 15 phút
export const globalLimiter = rateLimit({
  windowMs: 15 * 60 * 1000, // 15 phút
  max: 200,
  standardHeaders: true,
  legacyHeaders: false,
  message: {
    status: 'error',
    message: 'Quá nhiều yêu cầu từ IP này, vui lòng thử lại sau 15 phút.',
  },
});

// ─── 2. AUTH LIMITER: Đăng nhập / Đăng ký ────────────────────────────────────
// Chặn nếu 1 IP thử đăng nhập quá 10 lần trong 15 phút
export const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000, // 15 phút
  max: 10,
  standardHeaders: true,
  legacyHeaders: false,
  skipSuccessfulRequests: true, // Không đếm các request thành công
  message: {
    status: 'error',
    message: 'Đăng nhập thất bại quá nhiều lần. Vui lòng thử lại sau 15 phút.',
  },
});

// ─── 3. ADMIN LIMITER: Đăng nhập Admin ───────────────────────────────────────
// Nghiêm ngặt hơn: chỉ cho 5 lần trong 15 phút
export const adminAuthLimiter = rateLimit({
  windowMs: 15 * 60 * 1000, // 15 phút
  max: 5,
  standardHeaders: true,
  legacyHeaders: false,
  skipSuccessfulRequests: true,
  message: {
    status: 'error',
    message: 'Quá nhiều lần thử đăng nhập Admin. Tài khoản tạm thời bị chặn 15 phút.',
  },
});

// ─── 4. OTP / EMAIL LIMITER: Gửi email OTP ───────────────────────────────────
// Chặn spam gửi OTP: tối đa 3 lần trong 10 phút
export const otpLimiter = rateLimit({
  windowMs: 10 * 60 * 1000, // 10 phút
  max: 3,
  standardHeaders: true,
  legacyHeaders: false,
  message: {
    status: 'error',
    message: 'Đã gửi quá nhiều mã OTP. Vui lòng đợi 10 phút trước khi thử lại.',
  },
});
