FROM node:20-slim

# Cài đặt openssl vì Prisma yêu cầu thư viện này
RUN apt-get update -y && apt-get install -y openssl && rm -rf /var/lib/apt/lists/*

# Thiết lập thư mục làm việc
WORKDIR /app

# Copy package.json và package-lock.json
COPY package*.json ./

# Cài đặt dependencies
RUN npm install

# Copy toàn bộ mã nguồn
COPY . .

# Tạo Prisma Client
RUN npx prisma generate

# Build TypeScript sang JavaScript (vào thư mục dist)
RUN npx tsc

# Expose port
EXPOSE 3000

# Khởi động ứng dụng
# Lưu ý: Chạy prisma db push để tự động đồng bộ schema với MySQL trước khi chạy app
CMD npx prisma db push && node dist/index.js
