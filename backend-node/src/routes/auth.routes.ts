import { Router } from 'express';
import * as authController from '../controllers/auth.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

// Public routes
router.post('/send-otp', authController.sendOtp);
router.post('/register', authController.register);
router.post('/reset-password', authController.resetPassword);
router.post('/login', authController.login);
router.post('/google', authController.loginWithGoogle);

// Protected routes (Require JWT Token)
router.get('/me', authenticateJWT, authController.getCurrentUser);
router.put('/me', authenticateJWT, authController.updateProfile);
router.put('/change-password', authenticateJWT, authController.changePassword);

export default router;
