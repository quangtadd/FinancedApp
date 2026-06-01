import { Server as HttpServer } from 'http';
import { Server as SocketIOServer, Socket } from 'socket.io';

// Map userId (number) -> socketId (string)
const userSocketMap = new Map<number, string>();
// Map ngược: socketId (string) -> userId (number) — giúp disconnect nhanh hơn O(1)
const socketUserMap = new Map<string, number>();

let io: SocketIOServer;

/**
 * Khởi tạo Socket.IO server gắn vào HTTP server
 */
export function initSocketIO(httpServer: HttpServer): SocketIOServer {
  io = new SocketIOServer(httpServer, {
    cors: {
      origin: '*', // Cho phép mọi origin (flutter, web, ...)
      methods: ['GET', 'POST'],
    },
  });

  io.on('connection', (socket: Socket) => {
    console.log(`🔌 Socket connected: ${socket.id}`);

    // Client phải gửi sự kiện 'register' ngay sau khi connect kèm userId
    socket.on('register', (userId: number) => {
      if (!userId) return;

      // Nếu userId đã có socket cũ → ghi log overwrite (switch account hoặc reconnect)
      const oldSocketId = userSocketMap.get(userId);
      if (oldSocketId && oldSocketId !== socket.id) {
        console.log(`🔄 User ${userId} re-register: socket cũ ${oldSocketId} → mới ${socket.id}`);
        socketUserMap.delete(oldSocketId); // Dọn reverse map
      }

      userSocketMap.set(userId, socket.id);
      socketUserMap.set(socket.id, userId);
      console.log(`✅ User ${userId} đã đăng ký socket ${socket.id}`);
    });

    socket.on('disconnect', () => {
      // Dùng reverse map O(1) thay vì forEach O(n)
      const userId = socketUserMap.get(socket.id);
      if (userId !== undefined) {
        // Chỉ xóa nếu socket hiện tại vẫn là socket đang đăng ký của user đó
        // (tránh xóa nhầm khi user đã re-register sang socket mới)
        if (userSocketMap.get(userId) === socket.id) {
          userSocketMap.delete(userId);
          console.log(`❌ User ${userId} đã ngắt kết nối socket ${socket.id}`);
        }
        socketUserMap.delete(socket.id);
      }
    });
  });

  return io;
}

/**
 * Lấy instance Socket.IO (dùng trong controllers)
 */
export function getIO(): SocketIOServer {
  if (!io) {
    throw new Error('Socket.IO chưa được khởi tạo! Gọi initSocketIO() trước.');
  }
  return io;
}

/**
 * Gửi thông báo real-time tới một user cụ thể theo userId
 * @param userId - ID người nhận
 * @param event  - Tên sự kiện (vd: 'new_notification')
 * @param data   - Dữ liệu đính kèm
 */
export function emitToUser(userId: number, event: string, data: unknown): void {
  const socketId = userSocketMap.get(userId);
  if (socketId && io) {
    io.to(socketId).emit(event, data);
    console.log(`📨 Emit '${event}' tới user ${userId} (socket ${socketId})`);
  } else {
    console.log(`⚠️  User ${userId} chưa online, bỏ qua emit '${event}'`);
  }
}
