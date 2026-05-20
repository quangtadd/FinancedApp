FROM python:3.10-slim

# Thiết lập thư mục làm việc
WORKDIR /app

# Copy file requirements
COPY requirements.txt .

# Cài đặt thư viện
RUN pip install --no-cache-dir -r requirements.txt

# Copy toàn bộ mã nguồn
COPY . .

# Expose port (mặc định của FastAPI / Uvicorn thường là 8000)
EXPOSE 8000

# Khởi động ứng dụng (Uncomment dòng dưới khi bạn đã có file main.py)
# CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000", "--reload"]
