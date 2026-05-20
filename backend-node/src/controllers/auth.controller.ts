import { Request, Response } from 'express';
import nodemailer from 'nodemailer';
import * as authService from '../services/auth.service';

const otpStore = new Map<string, { code: string, expiresAt: number }>();

export const sendOtp = async (req: Request, res: Response): Promise<void> => {
  try {
    const { email } = req.body;
    if (!email) {
       res.status(400).json({ status: 'error', message: 'Vui lòng cung cấp email!' });
       return;
    }

    const otpCode = Math.floor(100000 + Math.random() * 900000).toString();
    const expiresAt = Date.now() + 5 * 60 * 1000;

    otpStore.set(email, { code: otpCode, expiresAt });
    console.log(`\n\n📢 [HỆ THỐNG] MÃ OTP CỦA [${email}] LÀ: ${otpCode}\n\n`);

    try {
      let transporter;
      
      // Nếu bạn đã thiết lập EMAIL thật trong .env
      if (process.env.EMAIL_USER && process.env.EMAIL_PASS) {
        transporter = nodemailer.createTransport({
          host: "smtp.gmail.com",
          port: 465, // Sử dụng SSL
          secure: true,
          auth: {
            user: process.env.EMAIL_USER,
            pass: process.env.EMAIL_PASS,
          },
        });
      } else {
        // Chưa có cấu hình thật -> Dùng tài khoản giả mạo (Ethereal)
        const testAccount = await nodemailer.createTestAccount();
        transporter = nodemailer.createTransport({
          host: "smtp.ethereal.email",
          port: 587,
          secure: false,
          auth: {
            user: testAccount.user,
            pass: testAccount.pass,
          },
        });
      }

      const fromAddress = (process.env.EMAIL_USER && process.env.EMAIL_PASS) 
        ? `"FinanceApp" <${process.env.EMAIL_USER}>` 
        : '"FinanceApp" <noreply@financeapp.com>';

      const info = await transporter.sendMail({
        from: fromAddress,
        to: email,
        subject: "Mã OTP xác thực đăng ký FinanceApp",
        text: `Mã OTP của bạn là: ${otpCode}. Mã hết hạn sau 5 phút.`,
        html: `<b>Mã OTP của bạn là: <span style="font-size:24px;color:blue;">${otpCode}</span></b><br>Hết hạn trong 5 phút.`
      });
      // Chỉ in link xem email rác nếu dùng Ethereal
      if (!(process.env.EMAIL_USER && process.env.EMAIL_PASS)) {
         console.log('Xem email ảo tại: %s', nodemailer.getTestMessageUrl(info));
      } else {
         console.log(`Đã gửi thành công OTP tới ${email}`);
      }
    } catch(err) {
       console.error('Lỗi gửi Email:', err);
    }

    res.status(200).json({ status: 'success', message: 'Mã OTP đã được gửi đến email của bạn.' });

  } catch (error: any) {
    res.status(500).json({ status: 'error', message: error.message });
  }
};

export const register = async (req: Request, res: Response): Promise<void> => {
  try {
    const { email, password, full_name, otp } = req.body;
    
    if (!email || !password || !otp) {
      res.status(400).json({ status: 'error', message: 'Vui lòng cung cấp email, mật khẩu và mã OTP!' });
      return;
    }

    const storedOtp = otpStore.get(email);
    if (!storedOtp || storedOtp.code !== otp) {
      res.status(400).json({ status: 'error', message: 'Mã OTP không chính xác!' });
      return;
    }
    if (Date.now() > storedOtp.expiresAt) {
      otpStore.delete(email);
      res.status(400).json({ status: 'error', message: 'Mã OTP đã hết thời gian hiệu lực!' });
      return;
    }

    otpStore.delete(email);

    const result = await authService.registerUser(email, password, full_name);
    res.status(201).json({ status: 'success', data: result });
  } catch (error: any) {
    res.status(400).json({ status: 'error', message: error.message });
  }
};

export const login = async (req: Request, res: Response): Promise<void> => {
  try {
    const { email, password } = req.body;

    if (!email || !password) {
      res.status(400).json({ status: 'error', message: 'Vui lòng cung cấp email và mật khẩu!' });
      return;
    }

    const result = await authService.loginUser(email, password);
    res.status(200).json({ status: 'success', data: result });
  } catch (error: any) {
    res.status(401).json({ status: 'error', message: error.message });
  }
};

export const getCurrentUser = async (req: Request, res: Response): Promise<void> => {
  try {
    const jwtUser = (req as any).user;
    const user = await authService.getUserById(jwtUser.userId);
    res.status(200).json({ status: 'success', data: user });
  } catch (error: any) {
    res.status(400).json({ status: 'error', message: error.message });
  }
};

export const updateProfile = async (req: Request, res: Response): Promise<void> => {
  try {
    const user = (req as any).user;
    const { full_name } = req.body;

    if (!full_name || full_name.trim().length === 0) {
      res.status(400).json({ status: 'error', message: 'Vui lòng cung cấp họ tên!' });
      return;
    }

    const updatedUser = await authService.updateUserProfile(user.userId, full_name.trim());
    res.status(200).json({ status: 'success', data: updatedUser });
  } catch (error: any) {
    res.status(400).json({ status: 'error', message: error.message });
  }
};

export const resetPassword = async (req: Request, res: Response): Promise<void> => {
  try {
    const { email, otp, newPassword } = req.body;
    
    if (!email || !otp || !newPassword) {
      res.status(400).json({ status: 'error', message: 'Vui lòng cung cấp email, OTP và mật khẩu mới!' });
      return;
    }

    const storedOtp = otpStore.get(email);
    if (!storedOtp || storedOtp.code !== otp) {
      res.status(400).json({ status: 'error', message: 'Mã OTP không chính xác!' });
      return;
    }
    if (Date.now() > storedOtp.expiresAt) {
      otpStore.delete(email);
      res.status(400).json({ status: 'error', message: 'Mã OTP đã hết thời gian hiệu lực!' });
      return;
    }

    otpStore.delete(email);

    await authService.updatePassword(email, newPassword);
    res.status(200).json({ status: 'success', message: 'Đặt lại mật khẩu thành công!' });
  } catch (error: any) {
    res.status(400).json({ status: 'error', message: error.message });
  }
};

export const loginWithGoogle = async (req: Request, res: Response): Promise<void> => {
  try {
    const { idToken } = req.body;
    if (!idToken) {
      res.status(400).json({ status: 'error', message: 'Thiếu mã ID Token của Google!' });
      return;
    }

    const result = await authService.googleLogin(idToken);
    res.status(200).json({ status: 'success', data: result });
  } catch (error: any) {
    res.status(401).json({ status: 'error', message: error.message });
  }
};

export const changePassword = async (req: Request, res: Response): Promise<void> => {
  try {
    const userId = (req as any).user?.userId;
    if (!userId) {
      res.status(401).json({ status: 'error', message: 'Không tìm thấy thông tin xác thực!' });
      return;
    }

    const { oldPassword, newPassword } = req.body;
    if (!oldPassword || !newPassword) {
      res.status(400).json({ status: 'error', message: 'Vui lòng cung cấp mật khẩu cũ và mới!' });
      return;
    }

    await authService.changePassword(userId, oldPassword, newPassword);
    res.status(200).json({ status: 'success', message: 'Đổi mật khẩu thành công!' });
  } catch (error: any) {
    res.status(400).json({ status: 'error', message: error.message });
  }
};
