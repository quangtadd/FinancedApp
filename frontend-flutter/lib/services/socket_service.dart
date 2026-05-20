import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'notification_service.dart';

/// Singleton service quản lý kết nối Socket.IO với backend.
/// Sử dụng: SocketService.instance.connect(userId, token)
class SocketService {
  // ---------- Singleton ----------
  static final SocketService instance = SocketService._internal();
  SocketService._internal();

  IO.Socket? _socket;
  bool _isConnected = false;

  // Danh sách listener bên ngoài đăng ký để nhận thông báo mới
  final List<Function(Map<String, dynamic>)> _notificationListeners = [];

  // ---------- Config ----------
  /// ⚠️ Thay địa chỉ IP này bằng IP máy tính chạy backend
  /// Android emulator: 10.0.2.2  |  iOS simulator: localhost  |  Real device: IP LAN của máy
  static const String _serverUrl = 'http://10.0.2.2:3000';

  // ---------- Connect / Disconnect ----------

  /// Kết nối Socket.IO và đăng ký userId với server
  void connect(int userId) {
    if (_isConnected) {
      print('⚠️ Socket đã kết nối, bỏ qua.');
      return;
    }

    _socket = IO.io(
      _serverUrl,
      IO.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .build(),
    );

    _socket!.connect();

    _socket!.onConnect((_) {
      _isConnected = true;
      print('✅ Socket.IO connected: ${_socket!.id}');
      // Đăng ký userId ngay sau khi kết nối thành công
      _socket!.emit('register', userId);
    });

    _socket!.on('new_notification', (data) {
      print('🔔 Nhận thông báo real-time: $data');
      final notif = Map<String, dynamic>.from(data as Map);
      
      // Hiển thị thông báo ra hệ thống (máy ảo/điện thoại thật)
      String title = 'Thông báo FinanceApp';
      String body = notif['message'] ?? 'Bạn có thông báo mới';
      
      // Tùy chỉnh tiêu đề theo type
      if (notif['type'] == 'DEBT_REMINDER') title = 'Nhắc nhở trả nợ';
      if (notif['type'] == 'DEBT_INVITATION') title = 'Sổ nợ mới';
      if (notif['type'] == 'DEBT_ACCEPTED') title = 'Xác nhận sổ nợ';
      if (notif['type'] == 'AUTO_DEPOSIT') title = 'Đóng quỹ tự động';
      
      NotificationService.instance.showNotification(
        title: title,
        body: body,
      );

      // Gọi tất cả listener đã đăng ký (để hiển thị trong app)
      for (final listener in _notificationListeners) {
        listener(notif);
      }
    });

    _socket!.onDisconnect((_) {
      _isConnected = false;
      print('❌ Socket.IO disconnected');
    });

    _socket!.onError((err) {
      print('⚠️ Socket.IO error: $err');
    });

    _socket!.onConnectError((err) {
      print('⚠️ Socket.IO connect error: $err');
    });
  }

  /// Ngắt kết nối và dọn sạch (gọi khi logout)
  void disconnect() {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _isConnected = false;
    _notificationListeners.clear();
    print('🔌 Socket.IO đã ngắt kết nối và dọn sạch.');
  }

  // ---------- Listener management ----------

  /// Đăng ký callback để nhận thông báo real-time
  void addNotificationListener(Function(Map<String, dynamic>) listener) {
    _notificationListeners.add(listener);
  }

  /// Hủy đăng ký callback (gọi trong dispose() của widget)
  void removeNotificationListener(Function(Map<String, dynamic>) listener) {
    _notificationListeners.remove(listener);
  }

  // ---------- Getters ----------
  bool get isConnected => _isConnected;
}
