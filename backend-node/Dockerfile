# ─── Stage 1: Builder ─────────────────────────────────────────
FROM node:20-slim AS builder

# Prisma yêu cầu openssl và ca-certificates
RUN apt-get update -y \
    && apt-get install -y openssl ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Copy manifest trước để tận dụng Docker layer cache
COPY package*.json ./
COPY prisma ./prisma/
COPY tsconfig.json ./

# Cài đủ dependencies (kể cả devDependencies để build TS)
RUN npm ci

# Generate Prisma Client
RUN npx prisma generate

# Copy source và build TypeScript → dist/
COPY src ./src/
RUN npx tsc

# ─── Stage 2: Runner (image gọn nhẹ hơn) ─────────────────────
FROM node:20-slim AS runner

RUN apt-get update -y \
    && apt-get install -y openssl ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Chỉ copy những gì cần để chạy production
COPY package*.json ./
RUN npm ci --omit=dev

# Copy Prisma schema + generated client từ builder
COPY --from=builder /app/prisma ./prisma/
COPY --from=builder /app/node_modules/.prisma ./node_modules/.prisma/

# Copy compiled JS
COPY --from=builder /app/dist ./dist/

# Copy thư mục public (nếu có file tĩnh)
COPY public ./public/

EXPOSE 3000

# Chạy prisma db push (tạo/cập nhật bảng) rồi mới start app
# Dùng shell form để pipe lệnh
CMD npx prisma db push --accept-data-loss && node dist/index.js
