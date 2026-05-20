# FinanceApp P2P: System Architecture and Project Summary

This document serves as the comprehensive technical summary of the FinanceApp P2P system. It is designed to quickly onboard developers to the codebase, business logic, and architectural design.

## 1. Tech Stack
- **Frontend**: Flutter (Dart) using basic State Management (`StatefulWidget`, `setState`), HTTP for API communication, and SharedPreferences for JWT storage.
- **Backend**: Node.js, Express, TypeScript.
- **Database**: MySQL managed via Prisma ORM.
- **Authentication**: JWT-based authentication.

## 2. Core Business Workflows

### A. Personal Finance (Income/Expense/Goals)
- Users have default categories for Income and Expense.
- They can create `Transaction`s linked to a `Wallet`.
- Users can create `SavingsGoal`s and allocate funds to them (`SavingsGoalTransaction`), which deducts from their primary wallet.

### B. Peer-to-Peer Debt Management (Linked Debts)
The core highlight of the app is its P2P debt tracking system. It allows users to record debts with non-system users (offline) or system users (linked via email).

#### Linked Debt Creation Workflow
1. User A creates a "Lend" or "Borrow" request and inputs User B's email.
2. The system locates User B.
3. Instead of immediately creating the transaction and deducting wallets, the system creates two mirrored `Debt` records:
   - `Debt A` (User A's perspective).
   - `Debt B` (User B's perspective, with type reversed).
4. Both debts are linked (`linkedDebtId` cross-reference) and placed in `WAITING_ACCEPTANCE` status.
5. User B sees the request in their UI and can choose to **Accept** or **Reject**.
6. If User B accepts, both debts transition to `PENDING`, and if `autoDeductWallet` was true during creation, the wallets of both users are automatically adjusted.

#### Linked Debt Repayment Workflow
1. When a Borrower decides to repay a portion of a linked debt, they submit a Repayment.
2. Because it is linked, the system does NOT deduct the wallet or reduce the remaining debt immediately.
3. The system creates a `RepaymentRequest` linked to the Lender's debt, with status `PENDING`.
4. A notification is sent to the Lender.
5. The Lender reviews the request in their Debt Details screen and clicks **Accept**.
6. Upon acceptance, the system wraps multiple steps in a Prisma transaction:
   - Sets the `RepaymentRequest` to `ACCEPTED`.
   - Decreases the `remainingAmount` for both `Debt A` and `Debt B`.
   - Optionally deducts the repayment amount from the Borrower's wallet and adds it to the Lender's wallet (recording `Transaction` objects for both).

## 3. Database Schema Overview (Prisma)

- **`User`**: Core user table (email, password hash, full name).
- **`Wallet`**: Stores user balance. (Currently designed around a primary personal wallet).
- **`Category`**: Income/Expense categories.
- **`Transaction`**: Records of money moving in and out of wallets.
- **`SavingsGoal`** & **`SavingsGoalTransaction`**: For personal tracking.
- **`Debt`**:
  - `type`: `LEND` or `BORROW`.
  - `status`: `PENDING`, `COMPLETED`, `WAITING_ACCEPTANCE`, `REJECTED`.
  - `linkedDebtId`: Optional. If not null, this debt is mirrored with another user's debt.
  - `counterpartyId`: The ID of the linked user.
  - `autoDeductWallet`: Indicates if wallet deduction should happen upon acceptance.
- **`RepaymentRequest`**:
  - Tracks pending repayments submitted by a Borrower for a linked Debt.
  - Has `amount`, `status` (`PENDING`, `ACCEPTED`, `REJECTED`), and links back to the Debt.
- **`UserNotification`**: Centralized notification table for alerts (e.g., Debt Requests, Reminders).

## 4. Source Code Structure

### Backend (`/backend-node`)
- **`src/controllers/`**: Contains core logic.
  - `auth.controller.ts`: Login, register.
  - `debt.controller.ts`: ALL debt workflows (create, accept/reject debt, repay, accept/reject repayment, reminders). This is the most complex file.
  - `transaction.controller.ts`, `wallet.controller.ts`, `stats.controller.ts`, etc.
- **`src/routes/`**: Express routers binding to controllers.
- **`src/middlewares/`**: JWT validation middleware.
- **`prisma/schema.prisma`**: The single source of truth for the database.

### Frontend (`/frontend-flutter`)
- **`lib/screens/`**:
  - `dashboard_screen.dart`: Home overview, stats.
  - `debt_screen.dart`: List of debts. Shows tags for `WAITING_ACCEPTANCE`.
  - `debt_detail_screen.dart`: Renders debt information, handles Repayment logic, renders pending Repayment Requests, and houses the Accept/Reject buttons for both Debts and Repayments.
  - `add_debt_screen.dart`: Form to create new debts.
- **`lib/services/`** or direct HTTP calls inside stateful widgets.

## 5. Potential Future Enhancements
- **WebSockets / Socket.io**: For real-time updates of notifications and debt acceptances without needing a manual refresh.
- **Multiple Wallets**: Support for credit cards, cash, bank transfers explicitly.
- **State Management Refactoring**: Migrating from pure `setState` to Provider, Riverpod, or BLoC for better scalability.
