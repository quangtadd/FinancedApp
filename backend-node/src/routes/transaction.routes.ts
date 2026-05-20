import { Router } from 'express';
import { addTransaction, getTransactions, deleteTransaction } from '../controllers/transaction.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

router.get('/', authenticateJWT, getTransactions);
router.post('/', authenticateJWT, addTransaction);
router.delete('/:id', authenticateJWT, deleteTransaction);

export default router;
