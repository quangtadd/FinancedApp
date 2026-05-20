import { Router } from 'express';
import { handleChat, clearHistory, getHistory } from '../controllers/chat.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

router.post('/message', authenticateJWT, handleChat);
router.delete('/history', authenticateJWT, clearHistory);
router.get('/history', authenticateJWT, getHistory);

export default router;
