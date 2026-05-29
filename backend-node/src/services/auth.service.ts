import prisma from '../lib/prisma';
import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { OAuth2Client } from 'google-auth-library';

const googleClient = new OAuth2Client(process.env.GOOGLE_CLIENT_ID);

export const registerUser = async (email: string, password_hash: string, full_name?: string) => {
  // 1. Check if email already exists
  const existingUser = await prisma.user.findUnique({ where: { email } });
  if (existingUser) throw new Error('Email này đã được sử dụng!');

  // 2. Hash password and save to DB
  const hashedPassword = await bcrypt.hash(password_hash, 10);
  const user = await prisma.user.create({
    data: { 
      email, 
      password_hash: hashedPassword, 
      full_name 
    },
  });

  return { id: user.id, email: user.email, full_name: user.full_name };
};

export const loginUser = async (email: string, password_hash: string) => {
  // 1. Find user
  const user = await prisma.user.findUnique({ where: { email } }) as any;
  if (!user) throw new Error('Tài khoản không tồn tại!');

  // 2. Kiểm tra tài khoản có bị khóa không
  if (user.isActive === false) throw new Error('Tài khoản của bạn đã bị khóa. Vui lòng liên hệ Admin!');

  // 3. Validate password
  if (!user.password_hash) throw new Error('Tài khoản này được đăng ký qua Google, vui lòng Đăng nhập bằng Google!');
  const isValid = await bcrypt.compare(password_hash, user.password_hash);
  if (!isValid) throw new Error('Mật khẩu không chính xác!');

  // 3. Generate JWT Token
  const token = jwt.sign(
    { userId: user.id, email: user.email },
    process.env.JWT_SECRET || 'super-secret-key-financeapp-12345',
    { expiresIn: '7d' } // Token expires in 7 days
  );

  return { token, user: { id: user.id, email: user.email, full_name: user.full_name } };
};

export const googleLogin = async (idToken: string) => {
  const ticket = await googleClient.verifyIdToken({
    idToken,
    audience: process.env.GOOGLE_CLIENT_ID,
  });
  const payload = ticket.getPayload();
  if (!payload || !payload.email) throw new Error('Token Google không hợp lệ!');

  let user = await prisma.user.findUnique({ where: { email: payload.email } }) as any;

  if (!user) {
    user = await prisma.user.create({
      data: { 
        email: payload.email, 
        full_name: payload.name 
      },
    });
  }

  // Kiểm tra tài khoản có bị khóa không
  if (user.isActive === false) throw new Error('Tài khoản của bạn đã bị khóa. Vui lòng liên hệ Admin!');

  const token = jwt.sign(
    { userId: user.id, email: user.email },
    process.env.JWT_SECRET || 'super-secret-key-financeapp-12345',
    { expiresIn: '7d' }
  );

  return { token, user: { id: user.id, email: user.email, full_name: user.full_name } };
};

export const getUserById = async (userId: number) => {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: { id: true, email: true, full_name: true, createdAt: true },
  });
  if (!user) throw new Error('Người dùng không tồn tại!');
  return user;
};

export const updateUserProfile = async (userId: number, full_name: string) => {
  const user = await prisma.user.update({
    where: { id: userId },
    data: { full_name },
    select: { id: true, email: true, full_name: true, createdAt: true },
  });
  return user;
};

export const updatePassword = async (email: string, password_hash: string) => {
  const user = await prisma.user.findUnique({ where: { email } });
  if (!user) throw new Error('Email không tồn tại trong hệ thống!');
  
  const hashedPassword = await bcrypt.hash(password_hash, 10);
  await prisma.user.update({
    where: { email },
    data: { password_hash: hashedPassword }
  });
  return true;
};

export const changePassword = async (userId: number, oldPassword: string, newPassword: string) => {
  const user = await prisma.user.findUnique({ where: { id: userId } });
  if (!user) throw new Error('Người dùng không tồn tại!');
  if (!user.password_hash) throw new Error('Tài khoản này được đăng nhập bằng Google, không có mật khẩu!');

  const isMatch = await bcrypt.compare(oldPassword, user.password_hash);
  if (!isMatch) throw new Error('Mật khẩu cũ không chính xác!');

  const hashedPassword = await bcrypt.hash(newPassword, 10);
  await prisma.user.update({
    where: { id: userId },
    data: { password_hash: hashedPassword }
  });
  return true;
};
