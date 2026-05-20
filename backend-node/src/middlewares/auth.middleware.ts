import { Request, Response, NextFunction } from 'express';
import jwt from 'jsonwebtoken';

export interface AuthRequest extends Request {
  user?: { userId: number; email: string };
}

export const authenticateJWT = (req: AuthRequest, res: Response, next: NextFunction): void => {
  const authHeader = req.headers.authorization;

  if (authHeader && authHeader.startsWith('Bearer ')) {
    const token = authHeader.split(' ')[1];

    jwt.verify(token, process.env.JWT_SECRET || 'super-secret-key-financeapp-12345', (err, user) => {
      if (err) {
        res.status(403).json({ status: 'error', message: 'Phiên đăng nhập không hợp lệ hoặc đã hết hạn.' });
        return;
      }
      req.user = user as { userId: number; email: string };
      next();
    });
  } else {
    res.status(401).json({ status: 'error', message: 'Yêu cầu Token xác thực ở Header!' });
  }
};
