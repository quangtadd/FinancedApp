import { Router } from 'express';
import { getMyNotifications, acceptInvitation, markNotificationAsRead } from '../controllers/notification.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

router.get('/', authenticateJWT, getMyNotifications);
router.post('/:id/accept', authenticateJWT, acceptInvitation);
router.post('/:id/read', authenticateJWT, markNotificationAsRead);

export default router;
