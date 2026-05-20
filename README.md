# FinanceApp P2P

FinanceApp P2P is a comprehensive personal finance and peer-to-peer debt management application. It helps users track their daily income and expenses, set savings goals, and manage debts with friends and family seamlessly.

## Key Features

1. **Personal Wallet Management**:
   - Track income, expenses, and current balances.
   - Categorize transactions with predefined or custom categories.
   - Set up savings goals and allocate funds towards them.

2. **Peer-to-Peer (P2P) Debt Management**:
   - Record loans (Cho vay) and debts (Đi vay).
   - Link debts with other users in the system via their Email.
   - **Acceptance Flow**: Linked debts require mutual agreement before affecting wallet balances.
   - **Repayment Workflow**: When a borrower repays a linked debt, a `RepaymentRequest` is created. The lender must approve it to officially record the transaction and adjust the debt balance.
   - Send push notifications and in-app alerts for debt reminders and repayment requests.

3. **Notifications**:
   - Receive alerts when a linked user requests a loan.
   - Receive notifications when a repayment request is submitted, accepted, or rejected.

4. **Statistics and Reports**:
   - View monthly/daily spending and income trends.
   - Compare financial performance with previous months.

## Technology Stack

- **Frontend**: Flutter
- **Backend**: Node.js, Express, TypeScript
- **Database**: MySQL, Prisma ORM
- **Containerization**: Docker & Docker Compose

## Quick Start

### 1. Backend (Node.js)

1. Navigate to the `backend-node` folder.
2. Install dependencies: `npm install`
3. Configure your `.env` file (Database URL, JWT Secret).
4. Apply Prisma schema: `npx prisma db push`
5. Generate Prisma Client: `npx prisma generate`
6. Start the server: `npm run dev`

Alternatively, use Docker:
```bash
docker-compose up --build
```

### 2. Frontend (Flutter)

1. Navigate to the `frontend-flutter` folder.
2. Install dependencies: `flutter pub get`
3. Run the app: `flutter run` (Ensure you have an emulator running).

## Architecture & Project Summary

For a detailed walkthrough of the system architecture, database schema, and core workflows, please refer to the `PROJECT_SUMMARY.md` file in this repository.
