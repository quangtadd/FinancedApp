import { Router } from 'express';
import * as authController from '../controllers/auth.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';
import { authLimiter, otpLimiter } from '../middlewares/rateLimiter.middleware';

const router = Router();

// Public routes
router.post('/send-otp', otpLimiter, authController.sendOtp);         // Max 3 lần / 10 phút
router.post('/register', authLimiter, authController.register);        // Max 10 lần / 15 phút
router.post('/reset-password', authController.resetPassword);
router.post('/login', authLimiter, authController.login);               // Max 10 lần / 15 phút
router.post('/google', authLimiter, authController.loginWithGoogle);    // Max 10 lần / 15 phút

// Protected routes (Require JWT Token)
router.get('/me', authenticateJWT, authController.getCurrentUser);
router.put('/me', authenticateJWT, authController.updateProfile);
router.put('/change-password', authenticateJWT, authController.changePassword);

export default router;
