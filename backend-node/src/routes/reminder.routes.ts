import { Router } from 'express';
import { setReminder, getReminder } from '../controllers/reminder.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

router.get('/:id', authenticateJWT, getReminder);
router.put('/:id', authenticateJWT, setReminder);

export default router;
