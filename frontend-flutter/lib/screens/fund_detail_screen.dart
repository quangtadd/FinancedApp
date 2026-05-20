import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

class FundDetailScreen extends StatefulWidget {
  final int fundId;
  final String fundName;
  final double balance;

  const FundDetailScreen({
    super.key,
    required this.fundId,
    required this.fundName,
    required this.balance,
  });

  @override
  _FundDetailScreenState createState() => _FundDetailScreenState();
}

class _FundDetailScreenState extends State<FundDetailScreen> {
  bool _isLoading = true;
  double _balance = 0.0;
  List<dynamic> _transactions = [];
  String _filter = 'month';
  bool _reminderEnabled = false;
  double? _reminderAmount;
  bool _hasUnsavedChanges = false;
  final TextEditingController _reminderAmountController = TextEditingController();

  double? _targetAmount;
  String? _inviteCode;
  double _myContribution = 0;
  String _myRole = 'MEMBER';
  List<dynamic> _withdrawRequests = [];
  List<dynamic> _members = [];

  // Giai đoạn 3: Tự động nạp tiền
  bool _autoDepositEnabled = false;
  final TextEditingController _autoAmountCtrl = TextEditingController();
  String _autoScheduleType = 'daily'; // 'daily' or 'monthly'
  TimeOfDay _autoTime = const TimeOfDay(hour: 8, minute: 0);
  int _autoDay = 1; // ngày trong tháng (1-28)
  bool _autoHasChanges = false;

  @override
  void initState() {
    super.initState();
    _balance = widget.balance;
    _fetchFundData();
    _fetchReminder();
    _fetchMembersAndRequests();
  }

  @override
  void dispose() {
    _reminderAmountController.dispose();
    _autoAmountCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchReminder() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final response = await http.get(
        Uri.parse('http://10.0.2.2:3000/api/reminders/${widget.fundId}'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body)['data'];
        setState(() {
          _reminderEnabled = data['reminderEnabled'] == true;
          _reminderAmount = data['reminderAmount'] != null
              ? double.tryParse(data['reminderAmount'].toString())
              : null;
          if (_reminderAmount != null) {
            _reminderAmountController.text = _reminderAmount!.toStringAsFixed(0);
          }
          _hasUnsavedChanges = false; // ẩn nút lưu sau khi tải
        });
      }
    } catch (e) {
      debugPrint('Lỗi fetch reminder: $e');
    }
  }

  Future<void> _saveReminder() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final amount = double.tryParse(_reminderAmountController.text.trim());
      final response = await http.put(
        Uri.parse('http://10.0.2.2:3000/api/reminders/${widget.fundId}'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'reminderEnabled': _reminderEnabled, 'reminderAmount': amount}),
      );
      final data = jsonDecode(response.body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(data['message'] ?? 'Đã lưu!'),
        backgroundColor: response.statusCode == 200 ? Colors.green : Colors.red,
      ));
      if (response.statusCode == 200) {
        setState(() => _hasUnsavedChanges = false); // ẩn nút lưu
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lỗi kết nối'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _fetchFundData() async {
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      const baseUrl = 'http://10.0.2.2:3000/api/funds';

      final response = await http.get(
        Uri.parse('$baseUrl/${widget.fundId}/transactions?filter=$_filter'),
        headers: {'Authorization': 'Bearer $token'},
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        setState(() {
          _transactions = data['data'] ?? [];
          if (data['fundInfo'] != null) {
            final target = data['fundInfo']['targetAmount'];
            if (target != null) {
              _targetAmount = double.tryParse(target.toString());
            }
            _inviteCode = data['fundInfo']['inviteCode']?.toString();
            // Cập nhật số dư quỹ tự động
            final bal = data['fundInfo']['balance'];
            if (bal != null) {
              _balance = double.tryParse(bal.toString()) ?? _balance;
            }
          }
          if (data['myContribution'] != null) {
            _myContribution = double.tryParse(data['myContribution'].toString()) ?? 0;
          }
        });
      }
    } catch (e) {
      debugPrint('Lỗi fetch fund: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
  Future<void> _fetchMembersAndRequests() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final membersRes = await http.get(
        Uri.parse('http://10.0.2.2:3000/api/funds/${widget.fundId}/members'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (membersRes.statusCode == 200) {
        final mData = jsonDecode(membersRes.body);
        setState(() => _myRole = mData['myRole'] ?? 'MEMBER');

        // Load auto-deposit settings từ danh sách members (tìm thành viên hiện tại)
        final myId = prefs.getInt('userId') ?? 0;
        final members = mData['data'] as List? ?? [];
        setState(() => _members = members);
        final myMember = members.firstWhere(
          (m) => m['userId'] == myId,
          orElse: () => null,
        );
        if (myMember != null) {
          final cronStr = myMember['autoDepositCron']?.toString() ?? '';
          final amountStr = myMember['autoDepositAmount']?.toString();
          setState(() {
            _autoDepositEnabled = myMember['autoDepositEnabled'] == true;
            if (amountStr != null) _autoAmountCtrl.text = double.tryParse(amountStr)?.toStringAsFixed(0) ?? '';
            if (cronStr.isNotEmpty) {
              final parts = cronStr.split(' ');
              if (parts.length == 2) {
                _autoScheduleType = 'monthly';
                _autoDay = int.tryParse(parts[0]) ?? 1;
                final timeParts = parts[1].split(':');
                _autoTime = TimeOfDay(hour: int.tryParse(timeParts[0]) ?? 8, minute: int.tryParse(timeParts[1]) ?? 0);
              } else if (parts.length == 1) {
                _autoScheduleType = 'daily';
                final timeParts = parts[0].split(':');
                _autoTime = TimeOfDay(hour: int.tryParse(timeParts[0]) ?? 8, minute: int.tryParse(timeParts[1]) ?? 0);
              }
            }
            _autoHasChanges = false;
          });
        }

        if (_myRole == 'OWNER' || _myRole == 'CO_OWNER') {
          final reqRes = await http.get(
            Uri.parse('http://10.0.2.2:3000/api/funds/${widget.fundId}/withdraw-requests'),
            headers: {'Authorization': 'Bearer $token'},
          );
          if (reqRes.statusCode == 200) {
            final reqData = jsonDecode(reqRes.body);
            setState(() => _withdrawRequests = reqData['data'] ?? []);
          }
        }
      }
    } catch (e) {
      debugPrint('Lỗi fetch members/requests: $e');
    }
  }

  Future<void> _updateMemberRole(int memberId, String newRole) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final response = await http.post(
        Uri.parse('http://10.0.2.2:3000/api/funds/${widget.fundId}/members/$memberId/role'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'role': newRole}),
      );
      final resData = jsonDecode(response.body);
      if (!mounted) return;
      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cập nhật quyền thành công!'), backgroundColor: Colors.green));
        _fetchMembersAndRequests(); // Refresh list
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(resData['message'] ?? 'Lỗi'), backgroundColor: Colors.red));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lỗi kết nối'), backgroundColor: Colors.red));
    }
  }

  Future<void> _saveAutoDeposit() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final amount = double.tryParse(_autoAmountCtrl.text.trim());
      String? cron;
      if (_autoDepositEnabled) {
        if (amount == null || amount < 500) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Số tiền tối thiểu là 500₫'), backgroundColor: Colors.red),
          );
          return;
        }
        final hh = _autoTime.hour.toString().padLeft(2, '0');
        final mm = _autoTime.minute.toString().padLeft(2, '0');
        if (_autoScheduleType == 'monthly') {
          cron = '${_autoDay.toString().padLeft(2, '0')} $hh:$mm';
        } else {
          cron = '$hh:$mm';
        }
      }
      final response = await http.post(
        Uri.parse('http://10.0.2.2:3000/api/funds/${widget.fundId}/auto-deposit'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'enabled': _autoDepositEnabled, 'amount': amount, 'cron': cron}),
      );
      final resData = jsonDecode(response.body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(resData['message'] ?? 'Đã lưu'),
        backgroundColor: response.statusCode == 200 ? Colors.teal : Colors.red,
        behavior: SnackBarBehavior.floating,
      ));
      if (response.statusCode == 200) setState(() => _autoHasChanges = false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lỗi kết nối'), backgroundColor: Colors.red),
      );
    }
  }

  Widget _buildAutoDepositCard() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.autorenew, color: Colors.indigo),
                      SizedBox(width: 8),
                      Text('Tự động nạp tiền',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    ],
                  ),
                  Switch(
                    value: _autoDepositEnabled,
                    activeThumbColor: Colors.indigo,
                    onChanged: (val) => setState(() {
                      _autoDepositEnabled = val;
                      _autoHasChanges = true;
                    }),
                  ),
                ],
              ),
              if (_autoDepositEnabled) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _autoAmountCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() => _autoHasChanges = true),
                  decoration: const InputDecoration(
                    labelText: 'Số tiền tự động nạp (₫)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.currency_exchange),
                  ),
                ),
                const SizedBox(height: 12),
                // Lịch trình
                Row(
                  children: [
                    const Text('Lịch: ', style: TextStyle(fontWeight: FontWeight.w500)),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Hàng ngày'),
                      selected: _autoScheduleType == 'daily',
                      selectedColor: Colors.indigo.shade100,
                      onSelected: (_) => setState(() {
                        _autoScheduleType = 'daily';
                        _autoHasChanges = true;
                      }),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Hàng tháng'),
                      selected: _autoScheduleType == 'monthly',
                      selectedColor: Colors.indigo.shade100,
                      onSelected: (_) => setState(() {
                        _autoScheduleType = 'monthly';
                        _autoHasChanges = true;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_autoScheduleType == 'monthly') ...[
                  Row(
                    children: [
                      const Text('Ngày trong tháng: '),
                      const SizedBox(width: 8),
                      DropdownButton<int>(
                        value: _autoDay,
                        items: List.generate(28, (i) => i + 1)
                          .map((d) => DropdownMenuItem(value: d, child: Text('Ngày $d')))
                          .toList(),
                        onChanged: (v) => setState(() {
                          _autoDay = v!;
                          _autoHasChanges = true;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                // Chọn giờ
                Row(
                  children: [
                    const Text('Giờ nạp: '),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: _autoTime,
                        );
                        if (picked != null) {
                          setState(() {
                          _autoTime = picked;
                          _autoHasChanges = true;
                        });
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.indigo.shade200),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.access_time, color: Colors.indigo, size: 18),
                            const SizedBox(width: 6),
                            Text(
                              '${_autoTime.hour.toString().padLeft(2, '0')}:${_autoTime.minute.toString().padLeft(2, '0')}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.indigo),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_autoHasChanges) SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _saveAutoDeposit,
                    icon: const Icon(Icons.save),
                    label: const Text('Lưu cài đặt tự động nạp'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigo,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.all(14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
              if (!_autoDepositEnabled)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Bật để hệ thống tự động trích tiền từ ví cá nhân nạp vào quỹ theo lịch cài sẵn.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _reviewWithdrawRequest(int reqId, String action) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final response = await http.post(
        Uri.parse('http://10.0.2.2:3000/api/funds/${widget.fundId}/withdraw-requests/$reqId/review'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'action': action}),
      );
      final resData = jsonDecode(response.body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(resData['message'] ?? 'Đã xử lý'),
        backgroundColor: response.statusCode == 200 ? Colors.green : Colors.red,
        behavior: SnackBarBehavior.floating,
      ));
      if (response.statusCode == 200) {
        // Cập nhật ngay lập tức — không cần thoát vào lại
        final req = _withdrawRequests.firstWhere(
          (r) => r['id'] == reqId,
          orElse: () => null,
        );
        setState(() {
          _withdrawRequests.removeWhere((r) => r['id'] == reqId);
          if (action == 'APPROVE' && req != null) {
            final amt = double.tryParse(req['amount'].toString()) ?? 0;
            _balance -= amt; // Trừ ngay số dư trên màn hình
          }
        });
        // Sau đó fetch lại để đồng bộ chính xác từ server
        _fetchFundData();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lỗi kết nối'), backgroundColor: Colors.red),
      );
    }
  }

  String _formatCurrency(double amount) {
    final abs = amount.abs();
    final formatted = abs.toStringAsFixed(0).replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (match) => '${match[1]}.',
        );
    return amount < 0 ? '-$formatted ₫' : '$formatted ₫';

  }

  void _showAddMoneyDialog() {
    final amountController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Thêm tiền vào quỹ'),
        content: TextField(
          controller: amountController,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: 'Nhập số tiền (từ quỹ cá nhân)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              final val = amountController.text.trim();
              if (val.isEmpty) return;
              final parsedVal = double.tryParse(val) ?? 0;
              if (parsedVal < 500) {
                 Navigator.pop(context);
                 ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                   content: const Row(children: [Icon(Icons.warning_amber_rounded, color: Colors.white, size: 28), SizedBox(width: 10), Expanded(child: Text('Số tiền quá nhỏ!\nTối thiểu phải là 500đ.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)))]),
                   backgroundColor: Colors.orange.shade800,
                   behavior: SnackBarBehavior.floating,
                   shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                   margin: const EdgeInsets.only(bottom: 80, left: 20, right: 20),
                   elevation: 10,
                 ));
                 return;
              }
              Navigator.pop(context);
              setState(() => _isLoading = true);
              try {
                final prefs = await SharedPreferences.getInstance();
                final token = prefs.getString('token');
                final response = await http.post(
                  Uri.parse('http://10.0.2.2:3000/api/funds/${widget.fundId}/add_money'),
                  headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
                  body: jsonEncode({'amount': double.parse(val)}),
                );
                final resData = jsonDecode(response.body);
                if (response.statusCode == 200) {
                  _balance += double.parse(val);
                  _fetchFundData();
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(resData['message'] ?? 'Đã thêm tiền!'), backgroundColor: Colors.green));
                } else {
                  setState(() => _isLoading = false);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(resData['message'] ?? 'Lỗi thêm tiền'), backgroundColor: Colors.red));
                }
              } catch (e) {
                setState(() => _isLoading = false);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Không thể kết nối máy chủ'), backgroundColor: Colors.red));
              }
            },
            child: const Text('Thêm'),
          ),
        ],
      ),
    );
  }

  void _showWithdrawMoneyDialog() async {
    // Lấy số tiền tối đa user có thể rút (phần họ đã góp còn lại)
    double maxWithdraw = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final res = await http.get(
        Uri.parse('http://10.0.2.2:3000/api/funds/${widget.fundId}/my-max-withdraw'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body)['data'];
        maxWithdraw = double.tryParse(data['maxWithdraw'].toString()) ?? 0;
      }
    } catch (_) {}

    if (!mounted) return;

    final amountController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Rút tiền từ quỹ', style: TextStyle(fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Thông tin đóng góp cá nhân
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(Icons.savings, size: 15, color: Colors.teal.shade800),
                      const SizedBox(width: 6),
                      Text(
                        'Tối đa có thể rút: ${_formatCurrency(maxWithdraw)}',
                        style: TextStyle(color: Colors.teal.shade800, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ]),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: amountController,
                keyboardType: TextInputType.number,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Nhập số tiền cần rút',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  prefixIcon: const Icon(Icons.monetization_on_outlined),
                  suffixIcon: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: Colors.teal.shade50,
                        foregroundColor: Colors.teal.shade700,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        minimumSize: const Size(0, 32),
                      ),
                      onPressed: maxWithdraw > 0
                          ? () {
                              amountController.text = maxWithdraw.ceil().toString();
                              setDlgState(() {});
                            }
                          : null,
                      child: const Text('Tối đa', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                ),
              ),
              if (maxWithdraw <= 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '⚠️ Bạn chưa góp tiền vào quỹ này.',
                    style: TextStyle(color: Colors.orange.shade700, fontSize: 12),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
            ElevatedButton(
              onPressed: maxWithdraw > 0
                  ? () {
                      final val = amountController.text.trim();
                      if (val.isEmpty) return;
                      final parsedVal = double.tryParse(val) ?? 0;
                      if (parsedVal < 500) {
                         Navigator.pop(ctx);
                         ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                           content: const Row(children: [Icon(Icons.warning_amber_rounded, color: Colors.white, size: 28), SizedBox(width: 10), Expanded(child: Text('Số tiền quá nhỏ!\nTối thiểu phải là 500đ.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)))]),
                           backgroundColor: Colors.orange.shade800,
                           behavior: SnackBarBehavior.floating,
                           shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                           margin: const EdgeInsets.only(bottom: 80, left: 20, right: 20),
                           elevation: 10,
                         ));
                         return;
                      }
                      Navigator.pop(ctx);
                      _confirmWithdrawMoney(val);
                    }
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Tiếp tục'),
            ),
          ],
        ),
      ),
    );
  }



  void _confirmWithdrawMoney(String val) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận Rút tiền'),
        content: Text('Bạn có chắc chắn muốn rút ${_formatCurrency(double.parse(val))} từ quỹ này không?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _isLoading = true);
              try {
                final prefs = await SharedPreferences.getInstance();
                final token = prefs.getString('token');
                final response = await http.post(
                  Uri.parse('http://10.0.2.2:3000/api/funds/${widget.fundId}/withdraw'),
                  headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
                  body: jsonEncode({'amount': double.parse(val)}),
                );
                final resData = jsonDecode(response.body);
                if (response.statusCode == 200) {
                  setState(() { _balance -= double.parse(val); });
                  _fetchFundData();
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(resData['message'] ?? 'Rút thành công!'), backgroundColor: Colors.green));
                } else {
                  setState(() => _isLoading = false);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(resData['message'] ?? 'Lỗi rút tiền'), backgroundColor: Colors.red));
                }
              } catch (e) {
                setState(() => _isLoading = false);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lỗi kết nối máy chủ'), backgroundColor: Colors.red));
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('Xác nhận Rút'),
          ),
        ],
      ),
    );
  }

  void _showInviteUserDialog() {
    final emailController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mời vào quỹ'),
        content: TextField(
          controller: emailController,
          decoration: const InputDecoration(hintText: 'Nhập email người dùng'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              final val = emailController.text.trim();
              if (val.isEmpty) return;
              Navigator.pop(context);
              try {
                final prefs = await SharedPreferences.getInstance();
                final token = prefs.getString('token');
                final response = await http.post(
                  Uri.parse('http://10.0.2.2:3000/api/funds/${widget.fundId}/invite'),
                  headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
                  body: jsonEncode({'email': val}),
                );
                final resData = jsonDecode(response.body);
                if (response.statusCode == 200) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã gửi lời mời!'), backgroundColor: Colors.green));
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(resData['message'] ?? 'Lỗi'), backgroundColor: Colors.red));
                }
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Không thể gửi lời mời.'), backgroundColor: Colors.red));
              }
            },
            child: const Text('Mời'),
          ),
        ],
      ),
    );
  }

  Widget _buildReminderCard() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.alarm, color: Colors.teal),
                      SizedBox(width: 8),
                      Text('Nhắc nhở hàng ngày',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    ],
                  ),
                  Switch(
                    value: _reminderEnabled,
                    activeThumbColor: Colors.teal,
                    onChanged: (val) => setState(() {
                      _reminderEnabled = val;
                      _hasUnsavedChanges = true;
                    }),
                  ),
                ],
              ),
              if (_reminderEnabled) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _reminderAmountController,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() => _hasUnsavedChanges = true),
                  decoration: const InputDecoration(
                    labelText: 'Số tiền nhắc bỏ vào mỗi ngày (₫)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.monetization_on_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                if (_hasUnsavedChanges) SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _saveReminder,
                    icon: const Icon(Icons.save),
                    label: const Text('Lưu cài đặt nhắc nhở'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.all(14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
              if (!_reminderEnabled)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Bật để nhận nhắc nhở bỏ tiền vào quỹ mỗi ngày lúc 8 giờ sáng.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMembersDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (_, scrollController) {
            return Column(
              children: [
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  width: 40, height: 4,
                  decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.people, color: Colors.blue),
                      const SizedBox(width: 8),
                      Text('Thành viên (${_members.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: _members.length,
                    itemBuilder: (context, index) {
                      final m = _members[index];
                      final user = m['user'];
                      final name = user?['full_name'] ?? user?['email'] ?? 'Vô danh';
                      final role = m['role'] ?? 'MEMBER';
                      final memberId = user?['id'];
                      final firstLetter = name.isNotEmpty ? name[0].toUpperCase() : '?';

                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Colors.teal.shade50,
                          child: Text(firstLetter, style: const TextStyle(color: Colors.teal, fontWeight: FontWeight.bold)),
                        ),
                        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w500)),
                        trailing: (_myRole == 'OWNER' && role != 'OWNER' && memberId != null)
                            ? DropdownButton<String>(
                                value: role,
                                isDense: true,
                                onChanged: (val) async {
                                  if (val != null && val != role) {
                                    Navigator.pop(ctx);
                                    await _updateMemberRole(memberId, val);
                                    if (!mounted) return;
                                    _showMembersDialog();
                                  }
                                },
                                items: const [
                                  DropdownMenuItem(value: 'MEMBER', child: Text('Thành viên', style: TextStyle(fontSize: 13))),
                                  DropdownMenuItem(value: 'CO_OWNER', child: Text('Đồng trưởng quỹ', style: TextStyle(fontSize: 13))),
                                ],
                              )
                            : Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: role == 'OWNER' ? Colors.red.shade50 : (role == 'CO_OWNER' ? Colors.orange.shade50 : Colors.grey.shade100),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  role == 'OWNER' ? 'Trưởng quỹ' : (role == 'CO_OWNER' ? 'Đồng trưởng quỹ' : 'Thành viên'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: role == 'OWNER' ? Colors.red : (role == 'CO_OWNER' ? Colors.orange.shade700 : Colors.grey.shade700),
                                    fontWeight: FontWeight.bold
                                  ),
                                ),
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

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (didPop) return;
        Navigator.pop(context, true);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context, true),
          ),
          title: Text(widget.fundName),

        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : CustomScrollView(
                slivers: [
                  // ── Header: Số dư, mục tiêu, cống hiến, mã mời, nút ──
                  SliverToBoxAdapter(
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      margin: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Colors.teal, Colors.cyan]),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          const Text('Tổng số dư quỹ', style: TextStyle(color: Colors.white70)),
                          const SizedBox(height: 5),
                          Text(
                            _formatCurrency(_balance),
                            style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                          if (_targetAmount != null) ...[
                            const SizedBox(height: 5),
                            Text('Mục tiêu: ${_formatCurrency(_targetAmount!)}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            const SizedBox(height: 5),
                            LinearProgressIndicator(
                              value: (_targetAmount! > 0) ? (_balance / _targetAmount!).clamp(0.0, 1.0) : 0,
                              backgroundColor: Colors.white30,
                              valueColor: const AlwaysStoppedAnimation<Color>(Colors.greenAccent),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Cống hiến của tôi: ${_formatCurrency(_myContribution)}',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500, fontSize: 13),
                              ),
                              if (_inviteCode != null)
                                GestureDetector(
                                  onTap: () {
                                    Clipboard.setData(ClipboardData(text: _inviteCode!));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('Đã copy mã mời!'), duration: Duration(seconds: 2)),
                                    );
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(8)),
                                    child: Row(children: [
                                      Text('Mã: $_inviteCode', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                                      const SizedBox(width: 4),
                                      const Icon(Icons.copy, color: Colors.white, size: 14),
                                    ]),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 15),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ElevatedButton(
                                onPressed: _showAddMoneyDialog,
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.teal),
                                child: const Text('+ Thêm tiền'),
                              ),
                              const SizedBox(width: 10),
                              ElevatedButton(
                                onPressed: _showWithdrawMoneyDialog,
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.redAccent),
                                child: const Text('- Rút tiền'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ── Thành viên (Hiển thị nổi bật) ──
                  if (_members.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 15, 18, 5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Thành viên (${_members.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                                TextButton(
                                  onPressed: _showMembersDialog,
                                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 0)),
                                  child: const Text('Quản lý', style: TextStyle(fontSize: 13, color: Colors.blue)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 65,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: _members.length + 1,
                                itemBuilder: (context, index) {
                                  if (index == _members.length) {
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 12),
                                      child: Column(
                                        children: [
                                          GestureDetector(
                                            onTap: _showInviteUserDialog,
                                            child: CircleAvatar(
                                              radius: 22,
                                              backgroundColor: Colors.grey.shade200,
                                              child: const Icon(Icons.add, color: Colors.grey),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          const Text('Mời', style: TextStyle(fontSize: 11, color: Colors.grey)),
                                        ],
                                      ),
                                    );
                                  }
                                  final m = _members[index];
                                  final u = m['user'];
                                  final name = u?['full_name'] ?? u?['email'] ?? '?';
                                  final isOwner = m['role'] == 'OWNER' || m['role'] == 'CO_OWNER';
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 12),
                                    child: Column(
                                      children: [
                                        CircleAvatar(
                                          radius: 22,
                                          backgroundColor: isOwner ? Colors.orange.shade100 : Colors.blue.shade100,
                                          child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?', style: TextStyle(color: isOwner ? Colors.orange.shade800 : Colors.blue.shade800, fontWeight: FontWeight.bold, fontSize: 16)),
                                        ),
                                        const SizedBox(height: 4),
                                        SizedBox(width: 44, child: Text(name.split('@').first, style: const TextStyle(fontSize: 11), overflow: TextOverflow.ellipsis, maxLines: 1, textAlign: TextAlign.center)),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  SliverToBoxAdapter(child: _buildReminderCard()),

                  // ── Tự động nạp tiền ──
                  SliverToBoxAdapter(child: _buildAutoDepositCard()),

                  // ── Yêu cầu rút tiền (Owner/Co-owner) ──
                  if ((_myRole == 'OWNER' || _myRole == 'CO_OWNER') && _withdrawRequests.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
                        child: Card(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          color: Colors.orange.shade50,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  const Icon(Icons.pending_actions, color: Colors.orange),
                                  const SizedBox(width: 8),
                                  Text('Yêu cầu rút tiền (${_withdrawRequests.length})',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                ]),
                                const Divider(),
                                ..._withdrawRequests.map((req) {
                                  final amt = double.tryParse(req['amount'].toString()) ?? 0;
                                  final u = req['user'] as Map<String, dynamic>?;
                                  final name = u?['full_name'] ?? u?['email'] ?? 'Thành viên';
                                  final note = req['note']?.toString() ?? '';
                                  final reqId = req['id'] as int;
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                          Text(_formatCurrency(amt), style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                                        ],
                                      ),
                                      if (note.isNotEmpty) Text(note, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                                      const SizedBox(height: 6),
                                      Row(children: [
                                        Expanded(
                                          child: OutlinedButton.icon(
                                            onPressed: () => _reviewWithdrawRequest(reqId, 'REJECT'),
                                            icon: const Icon(Icons.close, size: 16, color: Colors.red),
                                            label: const Text('Từ chối', style: TextStyle(color: Colors.red)),
                                            style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.red)),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: ElevatedButton.icon(
                                            onPressed: () => _reviewWithdrawRequest(reqId, 'APPROVE'),
                                            icon: const Icon(Icons.check, size: 16),
                                            label: const Text('Duyệt'),
                                            style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
                                          ),
                                        ),
                                      ]),
                                      const Divider(),
                                    ],
                                  );
                                }),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // ── Tiêu đề + Bộ lọc Giao dịch ──
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Giao dịch', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          DropdownButton<String>(
                            value: _filter,
                            onChanged: (val) {
                              if (val != null) { setState(() => _filter = val); _fetchFundData(); }
                            },
                            items: const [
                              DropdownMenuItem(value: 'day', child: Text('Hôm nay')),
                              DropdownMenuItem(value: 'week', child: Text('Tuần này')),
                              DropdownMenuItem(value: 'month', child: Text('Tháng này')),
                              DropdownMenuItem(value: 'all', child: Text('Tất cả')),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ── Danh sách giao dịch (cuộn cùng trang) ──
                  if (_transactions.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: Text('Chưa có đóng góp nào.', style: TextStyle(color: Colors.grey))),
                      ),
                    )
                  else
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final tx = _transactions[index];
                          final amount = double.tryParse(tx['amount'].toString()) ?? 0.0;
                          final isIncome = tx['type'] == 'INCOME';
                          final dateStr = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(tx['transactionDate']));
                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
                            child: ListTile(
                              leading: CircleAvatar(child: Icon(isIncome ? Icons.download : Icons.upload, color: isIncome ? Colors.green : Colors.red)),
                              title: Text(tx['user']['full_name'] ?? tx['user']['email']),
                              subtitle: Text(dateStr),
                              trailing: Text(
                                '${isIncome ? '+' : '-'} ${_formatCurrency(amount)}',
                                style: TextStyle(color: isIncome ? Colors.green : Colors.red, fontWeight: FontWeight.bold),
                              ),
                            ),
                          );
                        },
                        childCount: _transactions.length,
                      ),
                    ),

                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
      ),
    );
  }
}

