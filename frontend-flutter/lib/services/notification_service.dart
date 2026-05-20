import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/material.dart';
import 'dart:math';

class NotificationService {
  static final NotificationService instance = NotificationService._internal();
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  bool _isInitialized = false;

  // ID và tên kênh thông báo Android
  static const String _channelId = 'finance_app_channel';
  static const String _channelName = 'Thông báo FinanceApp';
  static const String _channelDesc =
      'Các thông báo nhắc nhở trả nợ, đóng quỹ, hóa đơn, v.v.';

  Future<void> init() async {
    if (_isInitialized) return;

    // ── Android: tạo notification channel (bắt buộc từ Android 8.0+) ──
    final androidPlugin = _notificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    // Xin quyền POST_NOTIFICATIONS (Android 13+)
    final granted = await androidPlugin?.requestNotificationsPermission();
    debugPrint('🔔 Quyền thông báo: $granted');

    // Tạo channel với độ ưu tiên cao nhất để hiện banner ngoài màn hình
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDesc,
        importance: Importance.max,        // HIGH_PRIORITY → hiện banner
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
    );

    // ── Cài đặt khởi tạo ──
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _notificationsPlugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        debugPrint('👆 Bấm vào thông báo: ${response.payload}');
      },
      // Xử lý khi bấm vào thông báo ở background (Android)
      onDidReceiveBackgroundNotificationResponse: _notificationTapBackground,
    );

    _isInitialized = true;
    debugPrint('✅ NotificationService đã khởi tạo xong');
  }

  /// Hiển thị thông báo hệ thống — xuất hiện dưới dạng banner ngoài màn hình
  Future<void> showNotification({
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_isInitialized) await init();

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      // Hiển thị banner khi app đang foreground
      fullScreenIntent: false,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      icon: '@mipmap/ic_launcher',
      // Ticker: text xuất hiện ở status bar
      ticker: title,
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final NotificationDetails platformDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    final id = Random().nextInt(100000);

    await _notificationsPlugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: platformDetails,
      payload: payload,
    );

    debugPrint('📣 Đã gửi thông báo hệ thống: [$title] $body');
  }
}

/// Handler chạy ở isolate riêng khi bấm thông báo lúc app bị kill
@pragma('vm:entry-point')
void _notificationTapBackground(NotificationResponse response) {
  debugPrint('🔕 (Background) Bấm thông báo: ${response.payload}');
}
