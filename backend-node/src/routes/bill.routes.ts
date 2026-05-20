import { Router } from 'express';
import { createBill, getMyBills, getBillDetails, deleteBill } from '../controllers/bill.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

router.get('/', authenticateJWT, getMyBills);
router.post('/', authenticateJWT, createBill);
router.get('/:id', authenticateJWT, getBillDetails);
router.delete('/:id', authenticateJWT, deleteBill);

export default router;
