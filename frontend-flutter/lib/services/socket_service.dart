import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'notification_service.dart';

/// Singleton service quản lý kết nối Socket.IO với backend.
/// Sử dụng: SocketService.instance.connect(userId)
class SocketService {
  // ---------- Singleton ----------
  static final SocketService instance = SocketService._internal();
  SocketService._internal();

  IO.Socket? _socket;
  bool _isConnected = false;
  int? _currentUserId; // ← Track userId đang đăng ký

  // Danh sách listener bên ngoài đăng ký để nhận thông báo mới
  final List<Function(Map<String, dynamic>)> _notificationListeners = [];

  // ---------- Config ----------
  /// ⚠️ Thay địa chỉ IP này bằng IP máy tính chạy backend
  /// Android emulator: 10.0.2.2  |  iOS simulator: localhost  |  Real device: IP LAN của máy
  static const String _serverUrl = 'http://10.0.2.2:3000';

  // ---------- Connect / Disconnect ----------

  /// Kết nối Socket.IO và đăng ký userId với server.
  /// Nếu socket đã connect với userId khác → tự động re-register.
  /// Nếu socket đã connect đúng userId → bỏ qua.
  void connect(int userId) {
    // Nếu đã connect với đúng userId → không làm gì
    if (_isConnected && _currentUserId == userId) {
      print('⚠️ Socket đã kết nối với userId=$userId, bỏ qua.');
      return;
    }

    // Nếu đang connect nhưng userId khác (switch account) → re-register ngay
    if (_isConnected && _currentUserId != userId && _socket != null) {
      print('🔄 Switch account: re-register userId=$userId (cũ: $_currentUserId)');
      _currentUserId = userId;
      _socket!.emit('register', userId);
      return;
    }

    // Chưa connect → khởi tạo mới
    _currentUserId = userId;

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
      // Dùng _currentUserId để đảm bảo luôn register đúng user hiện tại
      _socket!.emit('register', _currentUserId);
    });

    // Tự động re-register khi socket reconnect (mạng chập chờn)
    _socket!.on('reconnect', (_) {
      print('🔄 Socket reconnected, re-register userId=$_currentUserId');
      _socket!.emit('register', _currentUserId);
    });

    _socket!.on('new_notification', (data) async {
      print('🔔 Nhận thông báo real-time: $data');
      final notif = Map<String, dynamic>.from(data as Map);
      final String type = notif['type'] ?? '';

      // Hiển thị thông báo ra hệ thống (banner ngoài màn hình)
      String title = 'Thông báo MoneyFlow';
      String body = notif['message'] ?? 'Bạn có thông báo mới';

      // Tùy chỉnh tiêu đề theo type
      switch (type) {
        case 'DEBT_REMINDER':      title = '🔔 Nhắc nhở trả nợ';        break;
        case 'DEBT_INVITATION':    title = '📋 Sổ nợ mới';               break;
        case 'DEBT_ACCEPTED':      title = '✅ Xác nhận sổ nợ';          break;
        case 'DEBT_REJECTED':      title = '❌ Yêu cầu nợ bị từ chối';   break;
        case 'DEBT_REPAY_REQUEST': title = '💰 Yêu cầu xác nhận TT';     break;
        case 'DEBT_REPAY_ACCEPTED':title = '✅ Thanh toán được chấp nhận';break;
        case 'DEBT_REPAY_REJECTED':title = '❌ Thanh toán bị từ chối';    break;
        case 'FUND_INVITATION':    title = '🤝 Lời mời tham gia quỹ';    break;
        case 'FUND_GOAL_REACHED':  title = '🎉 Đạt mục tiêu quỹ!';       break;
        case 'PIGGY_GOAL_REACHED': title = '🐷 Đạt mục tiêu ống heo!';   break;
        case 'AUTO_DEPOSIT':       title = '⚡ Đóng quỹ tự động';         break;
        case 'BUDGET_OVER':        title = '⚠️ Vượt hạn mức ngân sách';  break;
      }

      // Gửi banner hệ thống — await để đảm bảo gửi thành công trước khi tiếp tục
      try {
        await NotificationService.instance.showNotification(
          title: title,
          body: body,
          type: type,
        );
      } catch (e) {
        print('⚠️ Lỗi hiển thị thông báo hệ thống: $e');
      }

      // Gọi tất cả listener đã đăng ký (để hiển thị SnackBar trong app)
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
    _currentUserId = null; // ← Reset userId khi logout
    _notificationListeners.clear();
    print('🔌 Socket.IO đã ngắt kết nối và dọn sạch.');
  }

  // ---------- Listener management ----------

  /// Đăng ký callback để nhận thông báo real-time
  void addNotificationListener(Function(Map<String, dynamic>) listener) {
    if (!_notificationListeners.contains(listener)) {
      _notificationListeners.add(listener);
    }
  }

  /// Hủy đăng ký callback (gọi trong dispose() của widget)
  void removeNotificationListener(Function(Map<String, dynamic>) listener) {
    _notificationListeners.remove(listener);
  }

  // ---------- Getters ----------
  bool get isConnected => _isConnected;
  int? get currentUserId => _currentUserId;
}
