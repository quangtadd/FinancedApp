import { Request, Response, NextFunction } from 'express';
import jwt from 'jsonwebtoken';

export interface AdminRequest extends Request {
  adminUser?: { userId: number; email: string; role: string };
}

export const requireAdmin = (req: AdminRequest, res: Response, next: NextFunction): void => {
  const authHeader = req.headers.authorization;

  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    res.status(401).json({ status: 'error', message: 'Yêu cầu xác thực Admin!' });
    return;
  }

  const token = authHeader.split(' ')[1];
  jwt.verify(token, process.env.JWT_SECRET || 'super-secret-key-financeapp-12345', (err, decoded) => {
    if (err) {
      res.status(403).json({ status: 'error', message: 'Token không hợp lệ hoặc đã hết hạn.' });
      return;
    }
    const user = decoded as { userId: number; email: string; role: string };
    if (user.role !== 'ADMIN') {
      res.status(403).json({ status: 'error', message: 'Bạn không có quyền Admin!' });
      return;
    }
    req.adminUser = user;
    next();
  });
};
