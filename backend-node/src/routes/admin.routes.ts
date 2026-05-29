import { Router } from 'express';
import { adminLogin, getDashboardStats, getUsers, toggleUserStatus, getLogs } from '../controllers/admin.controller';
import { requireAdmin } from '../middlewares/admin.middleware';
import { adminAuthLimiter } from '../middlewares/rateLimiter.middleware';

const router = Router();

// Public - Admin Login (giới hạn 5 lần thử / 15 phút)
router.post('/login', adminAuthLimiter, adminLogin);

// Protected - Require Admin JWT
router.get('/stats', requireAdmin, getDashboardStats);
router.get('/users', requireAdmin, getUsers);
router.patch('/users/:id/toggle-status', requireAdmin, toggleUserStatus);
router.get('/logs', requireAdmin, getLogs);

export default router;
