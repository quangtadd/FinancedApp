import { Router } from 'express';
import { createFund, inviteToFund, getMyFunds, addMoneyToFund, withdrawFromFund, getFundTransactions, deleteFund, getMyMaxWithdraw, joinFundByCode, getWithdrawRequests, reviewWithdrawRequest, getFundMembers, updateMemberRole, updateAutoDeposit } from '../controllers/fund.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

router.get('/', authenticateJWT, getMyFunds);
router.post('/', authenticateJWT, createFund);
router.post('/join', authenticateJWT, joinFundByCode);
router.post('/:id/invite', authenticateJWT, inviteToFund);
router.post('/:id/add_money', authenticateJWT, addMoneyToFund);
router.post('/:id/withdraw', authenticateJWT, withdrawFromFund);
router.get('/:id/transactions', authenticateJWT, getFundTransactions);
router.get('/:id/my-max-withdraw', authenticateJWT, getMyMaxWithdraw); // Tối đa có thể rút
router.delete('/:id', authenticateJWT, deleteFund);

// Quản lý thành viên & Duyệt rút tiền (Giai đoạn 2)
router.get('/:id/members', authenticateJWT, getFundMembers);
router.post('/:id/members/:memberId/role', authenticateJWT, updateMemberRole);
router.get('/:id/withdraw-requests', authenticateJWT, getWithdrawRequests);
router.post('/:id/withdraw-requests/:reqId/review', authenticateJWT, reviewWithdrawRequest);
router.post('/:id/auto-deposit', authenticateJWT, updateAutoDeposit);

export default router;
