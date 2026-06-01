import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/material.dart';
import 'dart:math';

class NotificationService {
  static final NotificationService instance = NotificationService._internal();
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  bool _isInitialized = false;

  // ── Kênh thông báo chính (heads-up banner) ──
  static const String _channelId   = 'finance_app_high';
  static const String _channelName = 'Thông báo FinanceApp';
  static const String _channelDesc =
      'Nhắc nhở trả nợ, đóng quỹ, hóa đơn, mời tham gia...';

  Future<void> init() async {
    if (_isInitialized) return;

    final androidPlugin = _notificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    // Xin quyền POST_NOTIFICATIONS (Android 13+)
    final granted = await androidPlugin?.requestNotificationsPermission();
    debugPrint('🔔 Quyền thông báo Android: $granted');

    // Tạo channel Importance.max → Android hiển thị heads-up banner
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDesc,
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        enableLights: true,
        showBadge: true,
        ledColor: Color(0xFF2196F3),
      ),
    );

    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    // v21: initialize() dùng named params
    await _notificationsPlugin.initialize(
      settings: const InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      ),
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        debugPrint('👆 Bấm vào thông báo: ${response.payload}');
      },
      onDidReceiveBackgroundNotificationResponse: _notificationTapBackground,
    );

    _isInitialized = true;
    debugPrint('✅ NotificationService đã khởi tạo xong');
  }

  // ─────────────────────────────────────────────────────────────
  // Build AndroidNotificationDetails chuẩn với heads-up
  // ─────────────────────────────────────────────────────────────
  AndroidNotificationDetails _buildAndroidDetails({
    required String title,
    required String body,
    Color color = const Color(0xFF2196F3),
  }) {
    return AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,   // Bắt buộc để hiện banner
      priority: Priority.high,      // Heads-up notification
      ticker: title,
      color: color,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      styleInformation: BigTextStyleInformation(
        body,
        contentTitle: title,
        summaryText: 'MoneyFlow',
      ),
      icon: '@mipmap/ic_launcher',
      visibility: NotificationVisibility.public, // Hiện trên lock screen
      autoCancel: true,
    );
  }

  // ─────────────────────────────────────────────────────────────
  // API công khai
  // ─────────────────────────────────────────────────────────────

  /// Hiển thị thông báo hệ thống — heads-up banner ngoài màn hình
  Future<void> showNotification({
    required String title,
    required String body,
    String? payload,
    String type = '',
  }) async {
    if (!_isInitialized) await init();

    final androidDetails = _buildAndroidDetails(
      title: title,
      body: body,
      color: _colorForType(type),
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    // v21: show() dùng hoàn toàn named parameters
    await _notificationsPlugin.show(
      id: Random().nextInt(100000),
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      ),
      payload: payload ?? type,
    );

    debugPrint('📣 [NotificationService] [$type] "$title"');
  }

  // ─────────────────────────────────────────────────────────────
  // Màu accent theo loại thông báo
  // ─────────────────────────────────────────────────────────────
  Color _colorForType(String type) {
    switch (type) {
      case 'DEBT_REMINDER':
      case 'DEBT_INVITATION':
        return const Color(0xFFFF6B35);   // Cam
      case 'DEBT_ACCEPTED':
      case 'DEBT_REPAY_ACCEPTED':
        return const Color(0xFF4CAF50);   // Xanh lá
      case 'DEBT_REJECTED':
      case 'DEBT_REPAY_REJECTED':
        return const Color(0xFFF44336);   // Đỏ
      case 'DEBT_REPAY_REQUEST':
        return const Color(0xFF2196F3);   // Xanh dương
      case 'FUND_INVITATION':
        return const Color(0xFF9C27B0);   // Tím
      case 'FUND_GOAL_REACHED':
      case 'PIGGY_GOAL_REACHED':
        return const Color(0xFFFFC107);   // Vàng
      case 'AUTO_DEPOSIT':
        return const Color(0xFF00BCD4);   // Cyan
      case 'BUDGET_OVER':
        return const Color(0xFFFF5722);   // Deep orange
      default:
        return const Color(0xFF2196F3);
    }
  }
}

/// Handler chạy ở isolate riêng khi bấm thông báo lúc app bị kill
@pragma('vm:entry-point')
void _notificationTapBackground(NotificationResponse response) {
  debugPrint('🔕 (Background) Bấm thông báo: ${response.payload}');
}
