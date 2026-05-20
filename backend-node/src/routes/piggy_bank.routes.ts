import { Router } from 'express';
import { createPiggyBank, getMyPiggyBanks, addMoneyToPiggyBank, withdrawFromPiggyBank, getPiggyBankTransactions, deletePiggyBank, updatePiggyAutoDeposit, setPiggyTarget } from '../controllers/piggy_bank.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

router.post('/', authenticateJWT, createPiggyBank);
router.get('/', authenticateJWT, getMyPiggyBanks);
router.post('/:id/add', authenticateJWT, addMoneyToPiggyBank);
router.post('/:id/withdraw', authenticateJWT, withdrawFromPiggyBank);
router.get('/:id/transactions', authenticateJWT, getPiggyBankTransactions);
router.delete('/:id', authenticateJWT, deletePiggyBank);
router.put('/:id/auto-deposit', authenticateJWT, updatePiggyAutoDeposit);
router.put('/:id/target', authenticateJWT, setPiggyTarget);

export default router;
