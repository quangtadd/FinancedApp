import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import '../main.dart';
import '../services/socket_service.dart';
import 'login_screen.dart';
import 'add_transaction_screen.dart';
import 'profile_screen.dart';
import 'chat_screen.dart';
import 'fund_detail_screen.dart';
import 'piggy_bank_detail_screen.dart';
import 'budget_screen.dart';
import 'debt_screen.dart';
import 'bill_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  _DashboardScreenState createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _selectedIndex = 0;
  bool _isLoading = true;
  String _userName = '';
  double _balance = 0;
  double _totalIncome = 0;
  double _totalExpense = 0;
  List<dynamic> _transactions = [];
  String _filter = 'month'; // 'day', 'week', 'month', 'custom_date'
  DateTime? _selectedCustomDate;
  int _touchedIndex = -1;
  List<dynamic> _funds = [];
  List<dynamic> _piggyBanks = [];
  bool _showPiggyBank = false;
  List<dynamic> _notifications = [];
  Map<String, dynamic> _statsData = {};

  final List<Color> _categoryColors = const [
    Colors.redAccent, Colors.greenAccent, Colors.blueAccent,
    Colors.orangeAccent, Colors.purpleAccent, Colors.teal,
    Colors.amber, Colors.cyan, Colors.pinkAccent, Colors.lime
  ];

  Map<String, double> _getCategoryData() {
    Map<String, double> data = {};
    for (var tx in _transactions) {
      final isIncome = tx['type'] == 'INCOME';
      final prefix = isIncome ? 'Thu' : 'Chi';
      final catName = tx['category']?['name'] ?? 'Khác';
      final key = '$prefix: $catName';
      final amt = double.tryParse(tx['amount'].toString()) ?? 0.0;
      data[key] = (data[key] ?? 0) + amt;
    }
    return data;
  }

  String _getFilterLabel() {
    if (_filter == 'day') return 'hôm nay';
    if (_filter == 'week') return 'tuần này';
    if (_filter == 'month') return 'tháng này';
    if (_filter == 'custom_date' && _selectedCustomDate != null) {
      return DateFormat('dd/MM/yyyy').format(_selectedCustomDate!);
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    _loadUserName();
    _fetchData();
    _initSocket();
  }

  /// Khởi tạo kết nối Socket.IO sau khi có userId
  Future<void> _initSocket() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId');
    if (userId == null) return;
    SocketService.instance.connect(userId);
    SocketService.instance.addNotificationListener(_onRealtimeNotification);
  }

  /// Xử lý thông báo real-time từ Socket.IO
  void _onRealtimeNotification(Map<String, dynamic> notif) {
    if (!mounted) return;
    // Thêm thông báo mới vào đầu danh sách
    setState(() {
      _notifications.insert(0, notif);
    });
    // Hiện SnackBar với nội dung thông báo
    final message = notif['message']?.toString() ?? 'Bạn có thông báo mới!';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.notifications_active, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
        backgroundColor: Colors.blueGrey.shade800,
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        action: SnackBarAction(
          label: 'Xem',
          textColor: Colors.lightBlueAccent,
          onPressed: _showNotificationsDialog,
        ),
      ),
    );
  }

  @override
  void dispose() {
    SocketService.instance.removeNotificationListener(_onRealtimeNotification);
    super.dispose();
  }

  Future<void> _loadUserName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Ưu tiên lấy từ prefs cache
      final cachedName = prefs.getString('full_name') ?? '';
      final cachedEmail = prefs.getString('email') ?? '';
      if (mounted) {
        setState(() => _userName = cachedName.isNotEmpty ? cachedName : cachedEmail);
      }
      // Đồng bộ từ API
      final token = prefs.getString('token');
      if (token == null) return;
      final res = await http.get(
        Uri.parse('http://10.0.2.2:3000/api/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body)['data'];
        final fullName = (data['full_name'] ?? '').toString().trim();
        final email = (data['email'] ?? '').toString().trim();
        if (fullName.isNotEmpty) {
          await prefs.setString('full_name', fullName);
          if (mounted) setState(() => _userName = fullName);
        } else if (email.isNotEmpty) {
          await prefs.setString('email', email);
          if (mounted) setState(() => _userName = email);
        }
      }
    } catch (e) {
      debugPrint('Lỗi load user name: $e');
    }
  }

  Future<void> _deleteTransaction(int id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      const baseUrl = 'http://10.0.2.2:3000/api/transactions';
      final response = await http.delete(
        Uri.parse('$baseUrl/$id'),
        headers: {'Authorization': 'Bearer $token'},
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200 && data['status'] == 'success') {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã xoá giao dịch và hoàn tiền!'), backgroundColor: Colors.green),
        );
        _fetchData(); // Reload UI
      } else {
        throw Exception(data['message'] ?? 'Lỗi xóa giao dịch');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi: $e'), backgroundColor: Colors.red),
      );
    }
  }

  void _confirmDeleteTransaction(int id) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận xóa'),
        content: const Text('Bạn có chắc chắn muốn xóa giao dịch này không? Quá trình này không thể hoàn tác.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _deleteTransaction(id);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
  }
  Future<void> _handleRefresh() async {
    setState(() {
      _filter = 'month';
      _selectedCustomDate = null;
    });
    await _fetchData();
  }

  Future<void> _fetchData() async {
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      const baseUrl = 'http://10.0.2.2:3000/api';
      final headers = {'Authorization': 'Bearer $token'};

      String txUrl = '$baseUrl/transactions?filter=$_filter';
      if (_filter == 'custom_date' && _selectedCustomDate != null) {
        final dateStr = DateFormat('yyyy-MM-dd').format(_selectedCustomDate!);
        txUrl += '&date=$dateStr';
      }

      // Gọi song song nhưng không để 1 lỗi chặn tất cả
      final results = await Future.wait([
        http.get(Uri.parse(txUrl), headers: headers).catchError((e) { debugPrint('ERR transactions: $e'); return http.Response('{}', 500); }),
        http.get(Uri.parse('$baseUrl/funds'), headers: headers).catchError((e) { debugPrint('ERR funds: $e'); return http.Response('{}', 500); }),
        http.get(Uri.parse('$baseUrl/notifications'), headers: headers).catchError((e) { debugPrint('ERR notifications: $e'); return http.Response('{}', 500); }),
        http.get(Uri.parse('$baseUrl/stats'), headers: headers).catchError((e) { debugPrint('ERR stats: $e'); return http.Response('{}', 500); }),
        http.get(Uri.parse('$baseUrl/piggy_banks'), headers: headers).catchError((e) { debugPrint('ERR piggy_banks: $e'); return http.Response('{}', 500); }),
        http.get(Uri.parse('$baseUrl/auth/me'), headers: headers).catchError((e) { debugPrint('ERR auth/me: $e'); return http.Response('{}', 500); }),
      ]);

      final txRes = results[0];
      final fundRes = results[1];
      final notifRes = results[2];
      final statsRes = results[3];
      final piggyRes = results[4];
      final meRes = results[5];

      if (txRes.statusCode == 200) {
        final data = jsonDecode(txRes.body);
        if (data['data'] != null) {
          _balance = double.tryParse(data['data']['balance'].toString()) ?? 0.0;
          _totalIncome = double.tryParse(data['data']['totalIncome'].toString()) ?? 0.0;
          _totalExpense = double.tryParse(data['data']['totalExpense'].toString()) ?? 0.0;
          _transactions = data['data']['transactions'] ?? [];
        }
      }
      
      if (fundRes.statusCode == 200) {
        try { _funds = jsonDecode(fundRes.body)['data'] ?? []; } catch (_) {}
      }
      if (piggyRes.statusCode == 200) {
        try { _piggyBanks = jsonDecode(piggyRes.body)['data'] ?? []; } catch (_) {}
      }
      if (notifRes.statusCode == 200) {
        try { _notifications = jsonDecode(notifRes.body)['data'] ?? []; } catch (_) {}
      }
      if (statsRes.statusCode == 200) {
        try {
          final statsBody = jsonDecode(statsRes.body);
          _statsData = Map<String, dynamic>.from(statsBody['data'] ?? {});
          debugPrint('Stats loaded: ${_statsData.keys}');
        } catch (e) { debugPrint('ERR parsing stats: $e'); }
      } else {
        debugPrint('Stats API failed: ${statsRes.statusCode} ${statsRes.body}');
      }
      
      // Parse user name
      if (meRes.statusCode == 200) {
        try {
          final meData = jsonDecode(meRes.body)['data'];
          final fullName = (meData['full_name'] ?? '').toString().trim();
          final email = (meData['email'] ?? '').toString().trim();
          _userName = fullName.isNotEmpty ? fullName : email;
          final prefs2 = await SharedPreferences.getInstance();
          await prefs2.setString('full_name', _userName);
        } catch (_) {}
      }

      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Lỗi fetch data: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _logout() async {
    // Ngắt kết nối socket khi logout
    SocketService.instance.disconnect();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => LoginScreen()),
    );
  }

  void _showCreateFundDialog() {
    final nameController = TextEditingController();
    final targetController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tạo quỹ chung mới'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(hintText: 'Tên quỹ, ví dụ: Quỹ du lịch'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: targetController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: 'Mục tiêu (VND) - Có thể bỏ qua'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              final val = nameController.text.trim();
              if (val.isEmpty) return;
              Navigator.pop(context);
              setState(() => _isLoading = true);
              try {
                final prefs = await SharedPreferences.getInstance();
                final token = prefs.getString('token');
                await http.post(
                  Uri.parse('http://10.0.2.2:3000/api/funds'),
                  headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
                  body: jsonEncode({
                    'name': val,
                    'targetAmount': targetController.text.trim().isNotEmpty ? targetController.text.trim() : null
                  }),
                );
                _fetchData();
              } catch (e) {
                setState(() => _isLoading = false);
              }
            },
            child: const Text('Tạo'),
          ),
        ],
      ),
    );
  }

  void _showJoinFundDialog() {
    final codeController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tham gia bằng mã mời'),
        content: TextField(
          controller: codeController,
          decoration: const InputDecoration(hintText: 'Nhập mã mời (Vd: F-ABC-1234)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              final val = codeController.text.trim();
              if (val.isEmpty) return;
              Navigator.pop(context);
              setState(() => _isLoading = true);
              try {
                final prefs = await SharedPreferences.getInstance();
                final token = prefs.getString('token');
                final res = await http.post(
                  Uri.parse('http://10.0.2.2:3000/api/funds/join'),
                  headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
                  body: jsonEncode({'inviteCode': val}),
                );
                final d = jsonDecode(res.body);
                if (res.statusCode == 200) {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(d['message'] ?? 'Tham gia quỹ thành công')));
                  _fetchData();
                } else {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(d['message'] ?? 'Mã mời không đúng')));
                  setState(() => _isLoading = false);
                }
              } catch (e) {
                setState(() => _isLoading = false);
              }
            },
            child: const Text('Tham gia'),
          ),
        ],
      ),
    );
  }

  void _showCreatePiggyBankDialog() {
    final nameController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tạo ống heo mới'),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(hintText: 'Tên ống heo, ví dụ: Tiết kiệm mua xe'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              final val = nameController.text.trim();
              if (val.isEmpty) return;
              Navigator.pop(context);
              setState(() => _isLoading = true);
              try {
                final prefs = await SharedPreferences.getInstance();
                final token = prefs.getString('token');
                await http.post(
                  Uri.parse('http://10.0.2.2:3000/api/piggy_banks'),
                  headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
                  body: jsonEncode({'name': val}),
                );
                _fetchData();
              } catch (e) {
                setState(() => _isLoading = false);
              }
            },
            child: const Text('Tạo'),
          ),
        ],
      ),
    );
  }

  void _confirmDeletePiggyBank(int id, String name, double balance) {
    if (balance != 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ống heo "$name" còn tiền, hãy rút hết trước!'), backgroundColor: Colors.orange),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa ống heo'),
        content: Text('Bạn có chắc muốn xóa ống heo "$name"? Hành động này không thể hoàn tác.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final prefs = await SharedPreferences.getInstance();
              final token = prefs.getString('token');
              final response = await http.delete(
                Uri.parse('http://10.0.2.2:3000/api/piggy_banks/$id'),
                headers: {'Authorization': 'Bearer $token'},
              );
              final data = jsonDecode(response.body);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(data['message'] ?? (response.statusCode == 200 ? 'Đã xóa!' : 'Lỗi xóa')),
                backgroundColor: response.statusCode == 200 ? Colors.green : Colors.red,
              ));
              if (response.statusCode == 200) _fetchData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteFund(int id, String name, double balance) {
    if (balance != 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Quỹ "$name" còn tiền, hãy rút hết trước!'), backgroundColor: Colors.orange),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa quỹ'),
        content: Text('Bạn có chắc muốn xóa quỹ "$name"? Hành động này không thể hoàn tác.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final prefs = await SharedPreferences.getInstance();
              final token = prefs.getString('token');
              final response = await http.delete(
                Uri.parse('http://10.0.2.2:3000/api/funds/$id'),
                headers: {'Authorization': 'Bearer $token'},
              );
              final data = jsonDecode(response.body);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(data['message'] ?? (response.statusCode == 200 ? 'Đã xóa!' : 'Lỗi xóa')),
                backgroundColor: response.statusCode == 200 ? Colors.green : Colors.red,
              ));
              if (response.statusCode == 200) _fetchData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
  }

  void _showNotificationsDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollCtrl) {
            return Column(
              children: [
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  width: 40, height: 4,
                  decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4)),
                ),
                const Text('Thông báo', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const Divider(),
                Expanded(
                  child: _notifications.isEmpty
                    ? const Center(child: Text('Không có thông báo mới.', style: TextStyle(color: Colors.grey)))
                    : ListView.builder(
                        controller: scrollCtrl,
                        itemCount: _notifications.length,
                        itemBuilder: (_, i) {
                          final notif = _notifications[i];
                          final type = notif['type'] ?? '';
                          final isRead = notif['isRead'] == true;
                          final status = notif['status'] ?? '';

                          // Icon & màu sắc theo loại
                          Color bgColor;
                          Color iconColor;
                          IconData iconData;
                          String subtitle;

                          final isDark = Theme.of(ctx).brightness == Brightness.dark;
                          switch (type) {
                            case 'FUND_INVITATION':
                              bgColor = isDark ? Colors.blue.shade900.withOpacity(0.3) : Colors.blue.shade50;
                              iconColor = Colors.blue;
                              iconData = Icons.group_add;
                              subtitle = status == 'PENDING' ? 'Lời mời tham gia quỹ' : (status == 'ACCEPTED' ? 'Đã tham gia' : 'Đã từ chối');
                              break;
                            case 'WITHDRAW_REQUEST':
                              bgColor = isDark ? Colors.orange.shade900.withOpacity(0.3) : Colors.orange.shade50;
                              iconColor = Colors.orange.shade700;
                              iconData = Icons.payments_outlined;
                              subtitle = 'Yêu cầu rút tiền từ quỹ';
                              break;
                            case 'FUND_ALERT':
                              bgColor = isDark ? Colors.teal.shade900.withOpacity(0.3) : Colors.teal.shade50;
                              iconColor = Colors.teal;
                              iconData = Icons.account_balance_wallet_outlined;
                              subtitle = isRead ? 'Đã xem' : 'Thông báo quỹ';
                              break;
                            case 'REMINDER':
                              bgColor = isDark ? Colors.purple.shade900.withOpacity(0.3) : Colors.purple.shade50;
                              iconColor = Colors.purple;
                              iconData = Icons.alarm;
                              subtitle = isRead ? 'Đã xem' : 'Nhắc nhở';
                              break;
                            case 'BUDGET_OVER':
                              bgColor = isDark ? Colors.red.shade900.withOpacity(0.3) : Colors.red.shade50;
                              iconColor = Colors.red;
                              iconData = Icons.warning_amber;
                              subtitle = isRead ? 'Đã xem' : 'Vượt hạn mức ngân sách';
                              break;
                            case 'FUND_GOAL_REACHED':
                              bgColor = isDark ? Colors.amber.shade900.withOpacity(0.3) : Colors.amber.shade50;
                              iconColor = Colors.amber.shade800;
                              iconData = Icons.emoji_events;
                              subtitle = isRead ? 'Đã xem' : '🎉 Đạt mục tiêu quỹ!';
                              break;
                            case 'PIGGY_GOAL_REACHED':
                              bgColor = isDark ? Colors.pink.shade900.withOpacity(0.3) : Colors.pink.shade50;
                              iconColor = Colors.pink.shade800;
                              iconData = Icons.savings;
                              subtitle = isRead ? 'Đã xem' : '🐷 Đạt mục tiêu ống heo!';
                              break;
                            // ── DEBT notifications ──
                            case 'DEBT_INVITATION':
                              bgColor = isDark ? Colors.indigo.shade900.withOpacity(0.3) : Colors.indigo.shade50;
                              iconColor = Colors.indigo;
                              iconData = Icons.handshake_outlined;
                              subtitle = isRead ? 'Đã xem' : '📋 Yêu cầu ghi nhận sổ nợ mới';
                              break;
                            case 'DEBT_ACCEPTED':
                              bgColor = isDark ? Colors.green.shade900.withOpacity(0.3) : Colors.green.shade50;
                              iconColor = Colors.green.shade700;
                              iconData = Icons.check_circle_outline;
                              subtitle = isRead ? 'Đã xem' : '✅ Yêu cầu nợ được chấp nhận';
                              break;
                            case 'DEBT_REJECTED':
                              bgColor = isDark ? Colors.red.shade900.withOpacity(0.3) : Colors.red.shade50;
                              iconColor = Colors.red.shade700;
                              iconData = Icons.cancel_outlined;
                              subtitle = isRead ? 'Đã xem' : '❌ Yêu cầu nợ bị từ chối';
                              break;
                            case 'DEBT_REPAY_REQUEST':
                              bgColor = isDark ? Colors.cyan.shade900.withOpacity(0.3) : Colors.cyan.shade50;
                              iconColor = Colors.cyan.shade700;
                              iconData = Icons.payment;
                              subtitle = isRead ? 'Đã xem' : '💰 Yêu cầu xác nhận thanh toán';
                              break;
                            case 'DEBT_REPAY_ACCEPTED':
                              bgColor = isDark ? Colors.lightGreen.shade900.withOpacity(0.3) : Colors.lightGreen.shade50;
                              iconColor = Colors.lightGreen.shade700;
                              iconData = Icons.check_circle;
                              subtitle = isRead ? 'Đã xem' : '✅ Thanh toán được chấp nhận';
                              break;
                            case 'DEBT_REPAY_REJECTED':
                              bgColor = isDark ? Colors.deepOrange.shade900.withOpacity(0.3) : Colors.deepOrange.shade50;
                              iconColor = Colors.deepOrange.shade700;
                              iconData = Icons.money_off;
                              subtitle = isRead ? 'Đã xem' : '❌ Thanh toán bị từ chối';
                              break;
                            case 'DEBT_REMINDER':
                              bgColor = isDark ? Colors.orange.shade900.withOpacity(0.3) : Colors.orange.shade50;
                              iconColor = Colors.orange.shade800;
                              iconData = Icons.notifications_active;
                              subtitle = isRead ? 'Đã xem' : '🔔 Nhắc nhở trả nợ';
                              break;
                            default:
                              bgColor = isDark ? Colors.grey.shade800 : Colors.grey.shade100;
                              iconColor = Colors.grey;
                              iconData = Icons.notifications;
                              subtitle = isRead ? 'Đã xem' : 'Thông báo mới';
                          }

                          // Nút hành động theo loại
                          Widget? trailingWidget;
                          if (type == 'FUND_INVITATION' && status == 'PENDING') {
                            trailingWidget = ElevatedButton(
                              onPressed: () async {
                                Navigator.pop(ctx);
                                final prefs = await SharedPreferences.getInstance();
                                await http.post(
                                  Uri.parse('http://10.0.2.2:3000/api/notifications/${notif['id']}/accept'),
                                  headers: {'Authorization': 'Bearer ${prefs.getString('token')}'},
                                );
                                _fetchData();
                              },
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.blue, foregroundColor: Colors.white),
                              child: const Text('Tham gia'),
                            );
                          } else if (!isRead && (type == 'BUDGET_OVER' || type == 'REMINDER' || type == 'FUND_ALERT' || type == 'WITHDRAW_REQUEST' || type == 'FUND_GOAL_REACHED' || type == 'PIGGY_GOAL_REACHED')) {
                            trailingWidget = TextButton(
                              onPressed: () async {
                                final prefs = await SharedPreferences.getInstance();
                                await http.post(
                                  Uri.parse('http://10.0.2.2:3000/api/notifications/${notif['id']}/read'),
                                  headers: {'Authorization': 'Bearer ${prefs.getString('token')}'},
                                );
                                if (!mounted) return;
                                Navigator.pop(ctx);
                                _fetchData();
                              },
                              child: const Text('Đã hiểu'),
                            );
                          }

                          // Wrapper đặc biệt cho mục tiêu
                          final isGoal = (type == 'FUND_GOAL_REACHED' || type == 'PIGGY_GOAL_REACHED') && !isRead;
                          final isPiggyGoal = type == 'PIGGY_GOAL_REACHED';
                          return Container(
                            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            decoration: BoxDecoration(
                              gradient: isGoal
                                  ? LinearGradient(
                                      colors: isDark 
                                          ? (isPiggyGoal ? [Colors.pink.shade900.withOpacity(0.5), Colors.pinkAccent.shade700.withOpacity(0.5)] : [Colors.amber.shade900.withOpacity(0.5), Colors.orange.shade900.withOpacity(0.5)])
                                          : (isPiggyGoal ? [Colors.pink.shade100, Colors.pinkAccent.shade100] : [Colors.amber.shade100, Colors.orange.shade100]),
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    )
                                  : null,
                              color: isGoal ? null : (isRead ? (Theme.of(ctx).cardTheme.color ?? Theme.of(ctx).colorScheme.surface) : bgColor),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isGoal
                                    ? (isPiggyGoal ? Colors.pink.shade300 : Colors.amber.shade400)
                                    : (isRead ? Theme.of(ctx).dividerColor : iconColor.withOpacity(0.3)),
                                width: isGoal ? 1.5 : 1,
                              ),
                              boxShadow: isGoal
                                  ? [BoxShadow(color: isDark ? (isPiggyGoal ? Colors.pink.shade900.withOpacity(0.5) : Colors.amber.shade900.withOpacity(0.5)) : (isPiggyGoal ? Colors.pink.shade100 : Colors.amber.shade200), blurRadius: 8, offset: const Offset(0, 3))]
                                  : null,
                            ),
                            child: ListTile(
                              leading: isGoal
                                  ? Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(
                                          colors: isPiggyGoal ? [Colors.pink.shade400, Colors.pinkAccent] : [Colors.amber, Colors.orange.shade600],
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                        ),
                                      ),
                                      child: Icon(iconData, color: Colors.white, size: 22),
                                    )
                                  : CircleAvatar(
                                      backgroundColor: bgColor,
                                      child: Icon(iconData, color: iconColor, size: 22),
                                    ),
                              title: Text(
                                notif['message'] ?? '',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: isRead ? FontWeight.normal : FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(subtitle, style: TextStyle(color: iconColor, fontSize: 12)),
                              trailing: trailingWidget,
                            ),
                          );
                        },
                      ),
                ),
              ],
            );
          },
        );
      },
    );
  }


  String _formatCurrency(double amount) {
    // Hiển thị đầy đủ số, phân cách hàng nghìn bằng dấu chấm
    final abs = amount.abs();
    final formatted = abs
        .toStringAsFixed(0)
        .replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (match) => '${match[1]}.',
        );
    return amount < 0 ? '-$formatted ₫' : '$formatted ₫';
  }

  String _formatDateTime(String? isoDate) {
    if (isoDate == null || isoDate.isEmpty) return '';
    try {
      final date = DateTime.parse(isoDate).toLocal();
      return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }

  void _showTransactionDetail(BuildContext context, dynamic tx) {
    final isIncome = tx['type'] == 'INCOME';
    final categoryName = tx['category']?['name'] ?? 'Khác';
    final amount = double.tryParse(tx['amount'].toString()) ?? 0.0;
    final note = tx['note'] ?? 'Không có ghi chú';
    final dateStr = _formatDateTime(tx['transactionDate']);

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.center,
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  CircleAvatar(
                    radius: 25,
                    backgroundColor: isIncome
                        ? Colors.green.withOpacity(0.1)
                        : Colors.red.withOpacity(0.1),
                    child: Icon(
                      isIncome ? Icons.arrow_downward : Icons.arrow_upward,
                      color: isIncome ? Colors.green : Colors.red,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Text(
                      categoryName,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.attach_money, color: Colors.blueGrey),
                title: const Text(
                  'Số tiền',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                subtitle: Text(
                  '${isIncome ? '+' : '-'} ${_formatCurrency(amount)}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isIncome ? Colors.green : Colors.red,
                  ),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.access_time, color: Colors.blueGrey),
                title: const Text(
                  'Thời gian giao dịch',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                subtitle: Text(
                  dateStr,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.notes, color: Colors.blueGrey),
                title: const Text(
                  'Ghi chú',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                subtitle: Text(note, style: const TextStyle(fontSize: 16)),
              ),
              const SizedBox(height: 30),
              Row(
                children: [
                  if (!['Rút quỹ', 'Thêm vào quỹ', 'Nhận từ quỹ', 'Đóng quỹ', 'Bỏ ống heo', 'Góp ống heo', 'Đập heo', 'Nhận từ đập heo'].contains(tx['category']?['name']))
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final createdAt = tx['createdAt'] != null ? DateTime.tryParse(tx['createdAt'].toString()) : null;
                          final canDelete = createdAt != null && DateTime.now().difference(createdAt).inHours < 24;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ElevatedButton(
                                onPressed: canDelete ? () {
                                  Navigator.pop(context);
                                  _confirmDeleteTransaction(tx['id'] as int);
                                } : null,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: canDelete ? Colors.redAccent : Colors.grey.shade300,
                                  disabledBackgroundColor: Colors.grey.shade300,
                                  padding: const EdgeInsets.all(15),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(canDelete ? Icons.delete : Icons.lock, color: canDelete ? Colors.white : Colors.grey, size: 18),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Xoá Giao Dịch',
                                      style: TextStyle(color: canDelete ? Colors.white : Colors.grey, fontSize: 16),
                                    ),
                                  ],
                                ),
                              ),
                              if (!canDelete)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    'Đã quá 24 giờ, không thể xóa',
                                    style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
                                  ),
                                ),
                            ],
                          );
                        }
                      ),
                    ),
                  if (!['Rút quỹ', 'Thêm vào quỹ', 'Nhận từ quỹ', 'Đóng quỹ', 'Bỏ ống heo', 'Góp ống heo', 'Đập heo', 'Nhận từ đập heo'].contains(tx['category']?['name']))
                    const SizedBox(width: 15),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blueAccent,
                        padding: const EdgeInsets.all(15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(15),
                        ),
                      ),
                      child: const Text(
                        'Đóng',
                        style: TextStyle(color: Colors.white, fontSize: 16),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildGroupedTransactions() {
    Map<String, List<dynamic>> groupedTransactions = {};
    for (var tx in _transactions) {
      if (tx['transactionDate'] == null) continue;
      try {
        final date = DateTime.parse(tx['transactionDate']).toLocal();
        final dateStr =
            '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

        final now = DateTime.now();
        String label = dateStr;
        if (date.year == now.year &&
            date.month == now.month &&
            date.day == now.day) {
          label = 'Hôm nay - $dateStr';
        } else if (date.year == now.year &&
            date.month == now.month &&
            date.day == now.day - 1) {
          label = 'Hôm qua - $dateStr';
        }

        if (!groupedTransactions.containsKey(label)) {
          groupedTransactions[label] = [];
        }
        groupedTransactions[label]!.add(tx);
      } catch (_) {}
    }

    List<Widget> result = [];
    groupedTransactions.forEach((label, txs) {
      result.add(
        Padding(
          padding: const EdgeInsets.only(left: 20, top: 15, bottom: 5),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
                color: Colors.blueGrey,
              ),
            ),
          ),
        ),
      );

      for (var tx in txs) {
        final isIncome = tx['type'] == 'INCOME';
        final categoryName = tx['category']?['name'] ?? 'Khác';
        final amount = double.tryParse(tx['amount'].toString()) ?? 0.0;
        final note = tx['note'] ?? categoryName;
        final timeStr = _formatDateTime(tx['transactionDate']);

        result.add(
          _TransactionItem(
            icon: isIncome ? Icons.arrow_downward : Icons.arrow_upward,
            iconColor: isIncome ? Colors.green : Colors.red,
            title: note.isNotEmpty ? note : categoryName,
            subtitle: timeStr.isNotEmpty
                ? '$categoryName  •  $timeStr'
                : categoryName,
            amount: '${isIncome ? '+' : '-'} ${_formatCurrency(amount)}',
            isIncome: isIncome,
            onTap: () => _showTransactionDetail(context, tx),
          ),
        );
      }
    });
    return result;
  }

  Widget _buildGreetingHeader() {
    final hour = DateTime.now().hour;
    final String greeting;
    final String emoji;

    if (hour >= 5 && hour < 12) {
      greeting = 'Chào buổi sáng';
      emoji = '🌅';
    } else if (hour >= 12 && hour < 14) {
      greeting = 'Chào buổi trưa';
      emoji = '☀️';
    } else if (hour >= 14 && hour < 18) {
      greeting = 'Chào buổi chiều';
      emoji = '🌤️';
    } else {
      greeting = 'Chào buổi tối';
      emoji = '🌙';
    }

    // Lấy tên hiển thị:
    // - Nếu có full_name (ví dụ: "Nguyễn Quang Đạt") → lấy từ cuối (tất cả trừ họ)
    // - Nếu chỉ có email (quác đạt@gmail.com) → lấy phần trước @
    // - Fallback → "bạn"
    String displayName = 'bạn';
    if (_userName.isNotEmpty) {
      if (_userName.contains('@')) {
        // Là email → lấy phần trước @
        displayName = _userName.split('@').first;
      } else {
        // Là full name → lấy từ cuối (tên riêng)
        displayName = _userName.trim().split(' ').last;
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
      child: Row(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 8),
          RichText(
            text: TextSpan(
              style: TextStyle(fontSize: 15, color: Theme.of(context).textTheme.bodyMedium?.color),
              children: [
                TextSpan(text: '$greeting, '),
                TextSpan(
                  text: displayName,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const TextSpan(text: '!'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHomeTab() {
    final categoryData = _getCategoryData();
    final List<PieChartSectionData> pieSections = [];
    final List<Widget> legendWidgets = [];
    int colorIndex = 0;

    categoryData.forEach((key, value) {
      final color = _categoryColors[colorIndex % _categoryColors.length];
      final isTouched = colorIndex == _touchedIndex;
      final int copyIndex = colorIndex;

      pieSections.add(
        PieChartSectionData(
          color: color,
          value: value,
          title: '$key\n${_formatCurrency(value)}',
          showTitle: isTouched,
          titleStyle: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.bold),
          titlePositionPercentageOffset: 1.5,
          radius: isTouched ? 60 : 45,
        )
      );

      legendWidgets.add(
        GestureDetector(
          onTap: () {
            setState(() {
              _touchedIndex = _touchedIndex == copyIndex ? -1 : copyIndex;
            });
          },
          child: Container(
            color: Colors.transparent,
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Container(width: 14, height: 14, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Expanded(child: Text(key, style: TextStyle(fontWeight: isTouched ? FontWeight.bold : FontWeight.w600, fontSize: 13, color: isTouched ? color : null), overflow: TextOverflow.ellipsis)),
                Text(_formatCurrency(value), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: isTouched ? color : Colors.blueGrey)),
              ]
            ),
          ),
        )
      );
      colorIndex++;
    });

    return _isLoading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _handleRefresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                children: [
                  // Lời chào theo thời gian
                  _buildGreetingHeader(),

                  // Hero Card số dư
                  Container(
                    padding: const EdgeInsets.all(20),
                    margin: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Colors.blueAccent, Colors.indigo],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          spreadRadius: 1,
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Tổng số dư',
                              style: TextStyle(color: Colors.white70, fontSize: 16),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _formatCurrency(_balance),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _StatCard(
                              title: 'Thu ${_getFilterLabel()}',
                              amount: '+ ${_formatCurrency(_totalIncome)}',
                              color: Colors.greenAccent,
                            ),
                            _StatCard(
                              title: 'Chi ${_getFilterLabel()}',
                              amount: '- ${_formatCurrency(_totalExpense)}',
                              color: Colors.redAccent,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Biểu đồ tròn Thu Chi
                  Container(
                      margin: const EdgeInsets.symmetric(horizontal: 15),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10)],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Cơ cấu Thu - Chi', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                              DropdownButton<String>(
                                value: _filter,
                                underline: const SizedBox(),
                                icon: const Icon(Icons.expand_more, color: Colors.blueGrey),
                                dropdownColor: Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface,
                                style: const TextStyle(color: Colors.blueGrey, fontWeight: FontWeight.bold),
                                items: [
                                  const DropdownMenuItem(value: 'day', child: Text('Hôm nay')),
                                  const DropdownMenuItem(value: 'week', child: Text('Tuần này')),
                                  const DropdownMenuItem(value: 'month', child: Text('Tháng này')),
                                  DropdownMenuItem(
                                    value: 'custom_date',
                                    child: Text(_filter == 'custom_date' && _selectedCustomDate != null
                                        ? DateFormat('dd/MM').format(_selectedCustomDate!)
                                        : 'Ngày cụ thể...'),
                                  ),
                                ],
                                onChanged: (val) async {
                                  if (val == 'custom_date') {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: _selectedCustomDate ?? DateTime.now(),
                                      firstDate: DateTime(2000),
                                      lastDate: DateTime.now().add(const Duration(days: 365)),
                                      builder: (context, child) => Theme(
                                        data: Theme.of(context).copyWith(
                                          colorScheme: const ColorScheme.light(primary: Colors.blueAccent),
                                        ),
                                        child: child!,
                                      ),
                                    );
                                    if (picked != null) {
                                      setState(() {
                                        _selectedCustomDate = picked;
                                        _filter = 'custom_date';
                                      });
                                      _fetchData();
                                    }
                                  } else if (val != null) {
                                    setState(() => _filter = val);
                                    _fetchData();
                                  }
                                },
                              ),
                            ]
                          ),
                          const SizedBox(height: 5),
                          if (pieSections.isNotEmpty)
                            SizedBox(
                              height: 220,
                              child: PieChart(
                                PieChartData(
                                  pieTouchData: PieTouchData(
                                    touchCallback: (FlTouchEvent event, pieTouchResponse) {
                                      setState(() {
                                        if (!event.isInterestedForInteractions ||
                                            pieTouchResponse == null ||
                                            pieTouchResponse.touchedSection == null) {
                                          _touchedIndex = -1;
                                          return;
                                        }
                                        _touchedIndex = pieTouchResponse.touchedSection!.touchedSectionIndex;
                                      });
                                    },
                                  ),
                                  sectionsSpace: 2,
                                  centerSpaceRadius: 40,
                                  sections: pieSections,
                                ),
                              ),
                            )
                          else
                            const SizedBox(
                              height: 100,
                              child: Center(child: Text('Chưa có dữ liệu để vẽ biểu đồ', style: TextStyle(color: Colors.grey))),
                            ),
                          const SizedBox(height: 10),
                          if (legendWidgets.isNotEmpty)
                            Column(children: legendWidgets),
                        ],
                      ),
                    ),
                  const SizedBox(height: 20),

                  // Giao dịch gần đây (đã bị xóa do yêu cầu)

                  if (_transactions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(30),
                      child: Column(
                        children: [
                          Icon(
                            Icons.receipt_long,
                            size: 60,
                            color: Colors.grey.shade300,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Chưa có giao dịch nào',
                            style: TextStyle(
                              color: Colors.grey.shade500,
                              fontSize: 16,
                            ),
                          ),
                          const Text(
                            'Không phát sinh giao dịch trong thời gian này',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    )
                  else
                    ..._buildGroupedTransactions(),
                  const SizedBox(height: 80),
                ],
              ),
            ),
          );
  }

  // ====================================================
  // HELPER: tạo Card wrapper cho mỗi section biểu đồ
  // ====================================================
  Widget _chartCard({required String title, required Widget child, String? subtitle}) {
    return Builder(
      builder: (ctx) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Theme.of(ctx).cardTheme.color ?? Theme.of(ctx).colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.blueGrey)),
            ],
            const SizedBox(height: 15),
            child,
          ],
        ),
      ),
    );
  }

  String _shortCurrency(double v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(0)}K';
    return v.toStringAsFixed(0);
  }

  Widget _buildChartTab() {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_statsData.isEmpty) {
      return RefreshIndicator(
        onRefresh: _handleRefresh,
        child: ListView(children: const [
          SizedBox(height: 100),
          Center(child: Text('Chưa có dữ liệu thống kê.\nHãy thêm giao dịch trước!', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 16))),
        ]),
      );
    }

    final comparison = _statsData['comparison'] ?? {};
    final thisMonthData = comparison['thisMonth'] ?? {};
    final lastMonthData = comparison['lastMonth'] ?? {};
    final double tmIncome = (thisMonthData['income'] ?? 0).toDouble();
    final double tmExpense = (thisMonthData['expense'] ?? 0).toDouble();
    final double lmIncome = (lastMonthData['income'] ?? 0).toDouble();
    final double lmExpense = (lastMonthData['expense'] ?? 0).toDouble();

    final List topCats = _statsData['topExpenseCategories'] ?? [];
    final List monthlyTrend = _statsData['monthlyTrend'] ?? [];
    final double savingsRate = (_statsData['savingsRate'] ?? 0).toDouble();

    final Map<String, dynamic> dailyThisRaw = Map<String, dynamic>.from(_statsData['dailyThisMonth'] ?? {});

    List<FlSpot> thisMonthExpenseSpots = [];
    List<FlSpot> thisMonthIncomeSpots = [];
    double maxDailyVal = 0;

    for (int d = 1; d <= 31; d++) {
      final thisEntry = dailyThisRaw['$d'];
      final double thisExp = thisEntry != null ? (thisEntry['expense'] ?? 0).toDouble() : 0;
      final double thisInc = thisEntry != null ? (thisEntry['income'] ?? 0).toDouble() : 0;
      
      if (thisExp > 0 || d <= DateTime.now().day) {
        thisMonthExpenseSpots.add(FlSpot(d.toDouble(), thisExp));
      }
      if (thisInc > 0 || d <= DateTime.now().day) {
        thisMonthIncomeSpots.add(FlSpot(d.toDouble(), thisInc));
      }
      
      if (thisExp > maxDailyVal) maxDailyVal = thisExp;
      if (thisInc > maxDailyVal) maxDailyVal = thisInc;
    }

    final double barMaxY = [tmIncome, tmExpense, lmIncome, lmExpense].reduce((a, b) => a > b ? a : b) * 1.3;

    return RefreshIndicator(
      onRefresh: _handleRefresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          children: [
            const SizedBox(height: 10),

            // 1. SAVINGS RATE
            _chartCard(
              title: 'Tỷ lệ tiết kiệm tháng này',
              subtitle: 'Thu nhập - Chi phí = Tiết kiệm',
              child: Column(
                children: [
                  SizedBox(
                    height: 120,
                    width: 120,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          height: 110, width: 110,
                          child: CircularProgressIndicator(
                            value: savingsRate.clamp(0, 100) / 100,
                            strokeWidth: 12,
                            backgroundColor: Colors.grey.shade200,
                            valueColor: AlwaysStoppedAnimation(savingsRate >= 50 ? Colors.green : (savingsRate >= 20 ? Colors.orange : Colors.red)),
                          ),
                        ),
                        Text(
                          '${savingsRate.toStringAsFixed(1)}%',
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: savingsRate >= 50 ? Colors.green : (savingsRate >= 20 ? Colors.orange : Colors.red)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    savingsRate >= 50 ? 'Tuyệt vời! Bạn tiết kiệm rất tốt' : (savingsRate >= 20 ? 'Khá ổn, cố gắng hơn nhé!' : 'Cần cắt giảm chi tiêu!'),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),

            // 2. SO SÁNH THU CHI: THÁNG NÀY vs THÁNG TRƯỚC
            _chartCard(
              title: 'So sánh Thu - Chi',
              subtitle: 'Tháng này vs Tháng trước',
              child: SizedBox(
                height: 220,
                child: BarChart(
                  BarChartData(
                    alignment: BarChartAlignment.spaceAround,
                    maxY: barMaxY == 0 ? 100 : barMaxY,
                    barTouchData: BarTouchData(
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipItem: (group, gIdx, rod, rIdx) {
                          return BarTooltipItem(
                            _formatCurrency(rod.toY),
                            const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                          );
                        },
                      ),
                    ),
                    titlesData: FlTitlesData(
                      show: true,
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (val, meta) {
                            const titles = ['Thu\ntháng trước', 'Chi\ntháng trước', 'Thu\ntháng này', 'Chi\ntháng này'];
                            final idx = val.toInt();
                            if (idx >= 0 && idx < titles.length) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(titles[idx], textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w500)),
                              );
                            }
                            return const SizedBox();
                          },
                        ),
                      ),
                      leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 50, getTitlesWidget: (val, meta) => Text(_shortCurrency(val), style: const TextStyle(fontSize: 10)))),
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    ),
                    gridData: const FlGridData(show: true, drawVerticalLine: false),
                    borderData: FlBorderData(show: false),
                    barGroups: [
                      BarChartGroupData(x: 0, barRods: [BarChartRodData(toY: lmIncome, color: Colors.green.shade200, width: 22, borderRadius: const BorderRadius.vertical(top: Radius.circular(6)))]),
                      BarChartGroupData(x: 1, barRods: [BarChartRodData(toY: lmExpense, color: Colors.red.shade200, width: 22, borderRadius: const BorderRadius.vertical(top: Radius.circular(6)))]),
                      BarChartGroupData(x: 2, barRods: [BarChartRodData(toY: tmIncome, color: Colors.green, width: 22, borderRadius: const BorderRadius.vertical(top: Radius.circular(6)))]),
                      BarChartGroupData(x: 3, barRods: [BarChartRodData(toY: tmExpense, color: Colors.redAccent, width: 22, borderRadius: const BorderRadius.vertical(top: Radius.circular(6)))]),
                    ],
                  ),
                ),
              ),
            ),

            // 3. BIỂU ĐỒ ĐƯỜNG: XU HƯỚNG THU CHI THEO NGÀY
            if (thisMonthExpenseSpots.isNotEmpty || thisMonthIncomeSpots.isNotEmpty)
              _chartCard(
                title: 'Xu hướng Thu Chi theo ngày',
                subtitle: 'Mức thu (xanh) vs Mức chi (đỏ) tháng này',
                child: SizedBox(
                  height: 220,
                  child: LineChart(
                    LineChartData(
                      minX: 1,
                      maxX: 31,
                      minY: 0,
                      maxY: maxDailyVal * 1.2 == 0 ? 100 : maxDailyVal * 1.2,
                      lineTouchData: LineTouchData(
                        touchTooltipData: LineTouchTooltipData(
                          getTooltipItems: (spots) {
                            return spots.map((s) {
                              final dayLabel = 'Ngày ${s.x.toInt()}';
                              final amtLabel = _formatCurrency(s.y);
                              // s.barIndex == 0 là Thu, s.barIndex == 1 là Chi (dựa vào lineBarsData bên dưới)
                              final typeLabel = s.barIndex == 0 ? 'Thu' : 'Chi';
                              return LineTooltipItem(
                                '$dayLabel\n$typeLabel: $amtLabel',
                                TextStyle(color: s.bar.color ?? Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                              );
                            }).toList();
                          },
                        ),
                      ),
                      titlesData: FlTitlesData(
                        bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, interval: 5, getTitlesWidget: (val, meta) => Text('${val.toInt()}', style: const TextStyle(fontSize: 10)))),
                        leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 50, getTitlesWidget: (val, meta) => Text(_shortCurrency(val), style: const TextStyle(fontSize: 10)))),
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      ),
                      gridData: const FlGridData(show: true, drawVerticalLine: false),
                      borderData: FlBorderData(show: false),
                      lineBarsData: [
                        if (thisMonthIncomeSpots.isNotEmpty)
                          LineChartBarData(
                            spots: thisMonthIncomeSpots,
                            isCurved: true,
                            color: Colors.green,
                            barWidth: 3,
                            dotData: const FlDotData(show: false),
                            belowBarData: BarAreaData(show: true, color: Colors.green.withOpacity(0.15)),
                          ),
                        if (thisMonthExpenseSpots.isNotEmpty)
                          LineChartBarData(
                            spots: thisMonthExpenseSpots,
                            isCurved: true,
                            color: Colors.redAccent,
                            barWidth: 3,
                            dotData: const FlDotData(show: false),
                            belowBarData: BarAreaData(show: true, color: Colors.redAccent.withOpacity(0.15)),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

            // 4. TOP 5 DANH MỤC CHI TIÊU
            if (topCats.isNotEmpty)
              _chartCard(
                title: 'Top 5 danh mục chi nhiều nhất',
                subtitle: 'Tháng này',
                child: Column(
                  children: List.generate(topCats.length, (i) {
                    final cat = topCats[i];
                    final double amt = (cat['amount'] ?? 0).toDouble();
                    final double maxAmt = topCats.isNotEmpty ? (topCats[0]['amount'] ?? 1).toDouble() : 1;
                    final ratio = (amt / maxAmt).clamp(0.0, 1.0);
                    final color = _categoryColors[i % _categoryColors.length];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          SizedBox(width: 24, child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.blueGrey))),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(cat['name'].toString(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                const SizedBox(height: 4),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(value: ratio, minHeight: 8, backgroundColor: Colors.grey.shade200, valueColor: AlwaysStoppedAnimation(color)),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(_formatCurrency(amt), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: color)),
                        ],
                      ),
                    );
                  }),
                ),
              ),

            // 5. XU HƯỚNG 6 THÁNG
            if (monthlyTrend.isNotEmpty)
              _chartCard(
                title: 'Xu hướng 6 tháng gần nhất',
                subtitle: 'Thu (xanh) vs Chi (đỏ)',
                child: SizedBox(
                  height: 220,
                  child: BarChart(
                    BarChartData(
                      alignment: BarChartAlignment.spaceAround,
                      maxY: monthlyTrend.fold<double>(0, (maxVal, m) {
                        final inc = (m['income'] ?? 0).toDouble();
                        final exp = (m['expense'] ?? 0).toDouble();
                        final v = inc > exp ? inc : exp;
                        return v > maxVal ? v : maxVal;
                      }) * 1.3,
                      barTouchData: BarTouchData(
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipItem: (group, gIdx, rod, rIdx) {
                            final label = rIdx == 0 ? 'Thu' : 'Chi';
                            final amtStr = _formatCurrency(rod.toY);
                            return BarTooltipItem(
                              '$label: $amtStr',
                              const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                            );
                          },
                        ),
                      ),
                      titlesData: FlTitlesData(
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (val, meta) {
                              final idx = val.toInt();
                              if (idx >= 0 && idx < monthlyTrend.length) {
                                final monthStr = monthlyTrend[idx]['month'].toString().split('/')[0];
                                return Padding(padding: const EdgeInsets.only(top: 8), child: Text('T$monthStr', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500)));
                              }
                              return const SizedBox();
                            },
                          ),
                        ),
                        leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 50, getTitlesWidget: (val, meta) => Text(_shortCurrency(val), style: const TextStyle(fontSize: 10)))),
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      ),
                      gridData: const FlGridData(show: true, drawVerticalLine: false),
                      borderData: FlBorderData(show: false),
                      barGroups: List.generate(monthlyTrend.length, (i) {
                        final m = monthlyTrend[i];
                        return BarChartGroupData(x: i, barRods: [
                          BarChartRodData(toY: (m['income'] ?? 0).toDouble(), color: Colors.green, width: 12, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                          BarChartRodData(toY: (m['expense'] ?? 0).toDouble(), color: Colors.redAccent, width: 12, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                        ]);
                      }),
                    ),
                  ),
                ),
              ),

            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }


  Widget _buildFundsTab() {
    return _isLoading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _handleRefresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                children: [
                  const SizedBox(height: 15),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15.0),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark ? Colors.grey.shade800 : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(25),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _showPiggyBank = false),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                decoration: BoxDecoration(
                                  color: !_showPiggyBank ? Colors.indigo : Colors.transparent,
                                  borderRadius: BorderRadius.circular(25),
                                ),
                                child: Text('Quỹ chung', textAlign: TextAlign.center, style: TextStyle(color: !_showPiggyBank ? Colors.white : Theme.of(context).textTheme.bodyLarge?.color, fontWeight: FontWeight.bold, fontSize: 16)),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _showPiggyBank = true),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                decoration: BoxDecoration(
                                  color: _showPiggyBank ? Colors.pink : Colors.transparent,
                                  borderRadius: BorderRadius.circular(25),
                                ),
                                child: Text('Ống heo', textAlign: TextAlign.center, style: TextStyle(color: _showPiggyBank ? Colors.white : Theme.of(context).textTheme.bodyLarge?.color, fontWeight: FontWeight.bold, fontSize: 16)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  if (_showPiggyBank) ...[
                    Padding(
                       padding: const EdgeInsets.symmetric(horizontal: 15.0),
                       child: Row(
                         mainAxisAlignment: MainAxisAlignment.spaceBetween,
                         children: [
                           const Text(
                             'Ống heo cá nhân',
                             style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.pink),
                           ),
                           TextButton(
                             onPressed: _showCreatePiggyBankDialog,
                             child: const Text('+ Thêm ống heo', style: TextStyle(color: Colors.pink)),
                           ),
                         ],
                       ),
                    ),
                    if (_piggyBanks.isEmpty)
                       const Padding(
                         padding: EdgeInsets.all(20),
                         child: Center(child: Text('Bạn chưa có ống heo nào.\n(Nhấn + Thêm để bắt đầu)', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey))),
                       )
                    else
                       ListView.builder(
                         shrinkWrap: true,
                         physics: const NeverScrollableScrollPhysics(),
                         itemCount: _piggyBanks.length,
                         itemBuilder: (context, index) {
                           final piggy = _piggyBanks[index];
                           final piggyBalance = double.tryParse(piggy['balance'].toString()) ?? 0.0;
                           return GestureDetector(
                             onTap: () async {
                               final result = await Navigator.push(context, MaterialPageRoute(builder: (_) => PiggyBankDetailScreen(piggyBankId: piggy['id'], piggyBankName: piggy['name'], balance: piggyBalance)));
                               if (result == true) _fetchData();
                             },
                             onLongPress: () => _confirmDeletePiggyBank(piggy['id'] as int, piggy['name'], piggyBalance),
                             child: Container(
                               margin: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                               padding: const EdgeInsets.all(20),
                               decoration: BoxDecoration(
                                 color: Theme.of(context).brightness == Brightness.dark ? Colors.pink.shade900.withOpacity(0.3) : Colors.pink.shade50,
                                 borderRadius: BorderRadius.circular(20),
                                 border: Border.all(color: Colors.pink.shade300.withOpacity(0.5)),
                               ),
                               child: Row(
                                 children: [
                                   const Icon(Icons.savings, color: Colors.pink, size: 36),
                                   const SizedBox(width: 15),
                                   Expanded(
                                     child: Column(
                                       crossAxisAlignment: CrossAxisAlignment.start,
                                       children: [
                                         Text(piggy['name'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.pink), maxLines: 1, overflow: TextOverflow.ellipsis),
                                         const SizedBox(height: 5),
                                         Text(_formatCurrency(piggyBalance), style: TextStyle(color: Colors.pink.shade700, fontWeight: FontWeight.bold, fontSize: 14)),
                                       ]
                                     )
                                   ),
                                   if (piggyBalance == 0)
                                     IconButton(
                                       icon: Icon(Icons.delete_outline, color: Colors.red.shade400, size: 24),
                                       padding: EdgeInsets.zero,
                                       constraints: const BoxConstraints(),
                                       onPressed: () => _confirmDeletePiggyBank(piggy['id'] as int, piggy['name'], piggyBalance),
                                     ),
                                 ],
                               ),
                             ),
                           );
                         },
                       ),
                  ] else ...[
                    Padding(
                       padding: const EdgeInsets.symmetric(horizontal: 15.0),
                       child: Row(
                         mainAxisAlignment: MainAxisAlignment.spaceBetween,
                         children: [
                           const Text(
                             'Quỹ chung & Nhóm',
                             style: TextStyle(
                               fontSize: 18,
                               fontWeight: FontWeight.bold,
                             ),
                           ),
                           Row(
                             children: [
                               TextButton(
                                 onPressed: _showJoinFundDialog,
                                 child: const Text('+ Mã mời', style: TextStyle(color: Colors.orange)),
                               ),
                               TextButton(
                                 onPressed: _showCreateFundDialog,
                                 child: const Text('+ Lập quỹ'),
                               ),
                             ],
                           )
                         ],
                       ),
                    ),
                    if (_funds.isEmpty)
                       const Padding(
                         padding: EdgeInsets.all(20),
                         child: Center(child: Text('Bạn chưa tham gia quỹ nào.\n(Nhấn + Lập quỹ để bắt đầu)', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey))),
                       )
                    else
                       ListView.builder(
                         shrinkWrap: true,
                         physics: const NeverScrollableScrollPhysics(),
                         itemCount: _funds.length,
                         itemBuilder: (context, index) {
                           final fund = _funds[index];
                           final fundBalance = double.tryParse(fund['balance'].toString()) ?? 0.0;
                           return GestureDetector(
                             onTap: () async {
                               final result = await Navigator.push(context, MaterialPageRoute(builder: (_) => FundDetailScreen(fundId: fund['id'], fundName: fund['name'], balance: fundBalance)));
                               if (result == true) _fetchData();
                             },
                             onLongPress: () => _confirmDeleteFund(fund['id'] as int, fund['name'], fundBalance),
                             child: Container(
                               margin: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                               padding: const EdgeInsets.all(20),
                               decoration: BoxDecoration(
                                 color: Theme.of(context).brightness == Brightness.dark ? Colors.indigo.shade900.withOpacity(0.3) : Colors.indigo.shade50,
                                 borderRadius: BorderRadius.circular(20),
                                 border: Border.all(color: Colors.indigo.shade300.withOpacity(0.5)),
                               ),
                               child: Row(
                                 children: [
                                   const Icon(Icons.group_outlined, color: Colors.indigo, size: 36),
                                   const SizedBox(width: 15),
                                   Expanded(
                                     child: Column(
                                       crossAxisAlignment: CrossAxisAlignment.start,
                                       children: [
                                         Text(fund['name'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18), maxLines: 1, overflow: TextOverflow.ellipsis),
                                         const SizedBox(height: 5),
                                         Text(_formatCurrency(fundBalance), style: const TextStyle(color: Colors.indigo, fontWeight: FontWeight.bold, fontSize: 14)),
                                       ]
                                     )
                                   ),
                                   if (fundBalance == 0)
                                     IconButton(
                                       icon: Icon(Icons.delete_outline, color: Colors.red.shade400, size: 24),
                                       padding: EdgeInsets.zero,
                                       constraints: const BoxConstraints(),
                                       onPressed: () => _confirmDeleteFund(fund['id'] as int, fund['name'], fundBalance),
                                     ),
                                 ],
                               ),
                             ),
                           );
                         },
                       ),
                  ],
                  const SizedBox(height: 80),
                ]
              )
            )
          );
  }
  @override
  Widget build(BuildContext context) {
    // Nội dung theo tab
    final List<Widget> pages = [
      _buildHomeTab(),
      _buildChartTab(),
      _buildFundsTab(),
      const BudgetScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
              title: Text(
                _selectedIndex == 0 ? 'Tổng quan' : (_selectedIndex == 1 ? 'Biểu đồ' : (_selectedIndex == 2 ? 'Quỹ' : 'Ngân sách')),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              actions: [
                  IconButton(
                    icon: Stack(
                      children: [
                        const Icon(Icons.notifications_none, color: Colors.blueGrey),
                        if (_notifications.any((n) => n['isRead'] == false))
                          Positioned(
                            right: 0, top: 0,
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle),
                              constraints: const BoxConstraints(minWidth: 10, minHeight: 10),
                            )
                          )
                      ]
                    ),
                    onPressed: _showNotificationsDialog,
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.menu, color: Colors.blueGrey),
                    onSelected: (value) {
                      if (value == 'profile') {
                        final appState = FinanceApp.appKey.currentState!;
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => ProfileScreen(
                            isDarkMode: appState.isDarkMode,
                            onToggleTheme: appState.toggleTheme,
                          )),
                        ).then((_) => _fetchData());
                      } else if (value == 'chat') {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const ChatScreen()),
                        );
                      } else if (value == 'debt') {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const DebtScreen()),
                        ).then((_) => _fetchData());
                      } else if (value == 'bill') {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const BillScreen()),
                        );
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                         value: 'profile',
                         child: Row(
                           children: [
                             Icon(Icons.person, color: Colors.blueGrey),
                             SizedBox(width: 10),
                             Text('Cá nhân'),
                           ],
                         ),
                      ),
                      const PopupMenuItem(
                        value: 'chat',
                        child: Row(
                          children: [
                            Icon(Icons.chat_bubble_outline, color: Colors.blueGrey),
                            SizedBox(width: 10),
                            Text('Trợ lý AI'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'debt',
                        child: Row(
                          children: [
                            Icon(Icons.handshake_outlined, color: Colors.blueGrey),
                            SizedBox(width: 10),
                            Text('Sổ nợ (Vay/Trả)'),
                          ],
                        ),
                      ),
                       const PopupMenuItem(
                         value: 'bill',
                         child: Row(
                           children: [
                             Icon(Icons.receipt_long, color: Colors.deepPurple),
                             SizedBox(width: 10),
                             Text('Chia tiền hóa đơn'),
                           ],
                         ),
                       ),
                    ],
                  ),
              ],
            ),
      body: IndexedStack(index: _selectedIndex, children: pages),
      bottomNavigationBar: BottomNavigationBar(
        items: const <BottomNavigationBarItem>[
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Trang chủ'),
          BottomNavigationBarItem(icon: Icon(Icons.pie_chart), label: 'Biểu đồ'),
          BottomNavigationBarItem(icon: Icon(Icons.account_balance_wallet), label: 'Quỹ'),
          BottomNavigationBarItem(icon: Icon(Icons.bar_chart_rounded), label: 'Ngân sách'),
        ],
        currentIndex: _selectedIndex,
        selectedItemColor: Colors.blueAccent,
        type: BottomNavigationBarType.fixed,
        onTap: (i) {
          setState(() {
            _selectedIndex = i;
          });
        },
      ),
      floatingActionButton: _selectedIndex == 0
          ? FloatingActionButton(
              heroTag: 'dashboard_fab_add',
              onPressed: () async {
                final result = await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const AddTransactionScreen(),
                  ),
                );
                if (result == true) _fetchData();
              },
              backgroundColor: Colors.blueAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
              child: const Icon(Icons.add, size: 30, color: Colors.white),
            )
          : null,
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String amount;
  final Color color;
  const _StatCard({
    required this.title,
    required this.amount,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        Text(
          amount,
          style: TextStyle(
            color: color,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}

class _TransactionItem extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final String amount;
  final bool isIncome;
  final VoidCallback? onTap;

  const _TransactionItem({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.amount,
    this.isIncome = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cardColor = Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: iconColor.withOpacity(0.15),
                  child: Icon(icon, color: iconColor),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  amount,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: isIncome ? Colors.green : Colors.red,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
