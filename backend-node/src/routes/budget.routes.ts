import { Router } from 'express';
import { getBudgets, setBudget, deleteBudget, getExpenseCategories } from '../controllers/budget.controller';
import { authenticateJWT } from '../middlewares/auth.middleware';

const router = Router();

router.get('/', authenticateJWT, getBudgets);
router.get('/categories', authenticateJWT, getExpenseCategories);
router.post('/', authenticateJWT, setBudget);
router.delete('/:id', authenticateJWT, deleteBudget);

export default router;
