import { Router } from 'express';
import { getDebts, createDebt, repayDebt, getDebtDetails, deleteDebt, remindDebt, acceptDebt, rejectDebt, acceptRepayment, rejectRepayment } from '../controllers/debt.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

router.get('/', authenticateJWT, getDebts);
router.post('/', authenticateJWT, createDebt);
router.post('/:id/accept', authenticateJWT, acceptDebt);
router.post('/:id/reject', authenticateJWT, rejectDebt);
router.post('/:id/repay', authenticateJWT, repayDebt);
router.post('/repayments/:requestId/accept', authenticateJWT, acceptRepayment);
router.post('/repayments/:requestId/reject', authenticateJWT, rejectRepayment);
router.post('/:id/remind', authenticateJWT, remindDebt);
router.get('/:id', authenticateJWT, getDebtDetails);
router.delete('/:id', authenticateJWT, deleteDebt);

export default router;
