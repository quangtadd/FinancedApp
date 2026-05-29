import { PrismaClient } from '@prisma/client';

// ─── SINGLETON PATTERN ────────────────────────────────────────────────────────
// Chỉ tạo DUY NHẤT 1 instance PrismaClient cho toàn bộ ứng dụng.
// Điều này giúp:
//   - Tránh tạo nhiều connection pool riêng biệt (từ 140 → 10 connections)
//   - Giảm RAM sử dụng
//   - Tránh lỗi "Too many connections" khi có nhiều user truy cập đồng thời
// ─────────────────────────────────────────────────────────────────────────────

const globalForPrisma = globalThis as unknown as { prisma: PrismaClient };

const prisma =
  globalForPrisma.prisma ||
  new PrismaClient({
    log: process.env.NODE_ENV === 'development'
      ? ['warn', 'error']   // Log warn + error khi dev
      : ['error'],           // Chỉ log error khi production
    errorFormat: 'minimal',
  });

if (process.env.NODE_ENV !== 'production') {
  globalForPrisma.prisma = prisma;
}

export default prisma;
