import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

class PiggyBankDetailScreen extends StatefulWidget {
  final int piggyBankId;
  final String piggyBankName;
  final double balance;

  const PiggyBankDetailScreen({
    super.key,
    required this.piggyBankId,
    required this.piggyBankName,
    required this.balance,
  });

  @override
  _PiggyBankDetailScreenState createState() => _PiggyBankDetailScreenState();
}

class _PiggyBankDetailScreenState extends State<PiggyBankDetailScreen> {
  bool _isLoading = true;
  double _balance = 0.0;
  double? _targetAmount;
  List<dynamic> _transactions = [];
  String _filter = 'all';

  // Nhắc nhở
  bool _reminderEnabled = false;
  bool _reminderHasChanges = false;
  final TextEditingController _reminderAmountController = TextEditingController();

  // Tự động nạp tiền
  bool _autoDepositEnabled = false;
  bool _autoHasChanges = false;
  final TextEditingController _autoAmountCtrl = TextEditingController();
  String _autoScheduleType = 'daily';
  TimeOfDay _autoTime = const TimeOfDay(hour: 8, minute: 0);
  int _autoDay = 1;

  @override
  void initState() {
    super.initState();
    _balance = widget.balance;
    _fetchData();
  }

  @override
  void dispose() {
    _reminderAmountController.dispose();
    _autoAmountCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchData() async {
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final headers = {'Authorization': 'Bearer $token'};
      final baseUrl = 'http://10.0.2.2:3000/api/piggy_banks/${widget.piggyBankId}';

      final txRes = await http.get(Uri.parse('$baseUrl/transactions?filter=$_filter'), headers: headers);
      if (txRes.statusCode == 200) {
        final data = jsonDecode(txRes.body);
        setState(() {
          _transactions = data['data'] ?? [];
          final info = data['piggyBankInfo'];
          if (info != null) {
            final bal = info['balance'];
            if (bal != null) _balance = double.tryParse(bal.toString()) ?? _balance;
            final target = info['targetAmount'];
            _targetAmount = target != null ? double.tryParse(target.toString()) : null;
            // Auto-deposit
            _autoDepositEnabled = info['autoDepositEnabled'] == true;
            final amt = info['autoDepositAmount']?.toString();
            if (amt != null) _autoAmountCtrl.text = double.tryParse(amt)?.toStringAsFixed(0) ?? '';
            final cronStr = info['autoDepositCron']?.toString() ?? '';
            if (cronStr.isNotEmpty) {
              final parts = cronStr.split(' ');
              if (parts.length == 2) {
                _autoScheduleType = 'monthly';
                _autoDay = int.tryParse(parts[0]) ?? 1;
                final tp = parts[1].split(':');
                _autoTime = TimeOfDay(hour: int.tryParse(tp[0]) ?? 8, minute: int.tryParse(tp[1]) ?? 0);
              } else {
                _autoScheduleType = 'daily';
                final tp = parts[0].split(':');
                _autoTime = TimeOfDay(hour: int.tryParse(tp[0]) ?? 8, minute: int.tryParse(tp[1]) ?? 0);
              }
            }
            _autoHasChanges = false;
            // Reminder
            _reminderEnabled = info['reminderEnabled'] == true;
            final remAmt = info['reminderAmount']?.toString();
            if (remAmt != null) _reminderAmountController.text = double.tryParse(remAmt)?.toStringAsFixed(0) ?? '';
            _reminderHasChanges = false;
          }
        });
      }
    } catch (e) {
      debugPrint('Lỗi fetch piggy_bank: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveReminder() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final amount = double.tryParse(_reminderAmountController.text.trim());
      final response = await http.put(
        Uri.parse('http://10.0.2.2:3000/api/reminders/${widget.piggyBankId}'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'reminderEnabled': _reminderEnabled, 'reminderAmount': amount}),
      );
      final data = jsonDecode(response.body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(data['message'] ?? 'Đã lưu!'),
        backgroundColor: response.statusCode == 200 ? Colors.green : Colors.red,
      ));
      if (response.statusCode == 200) setState(() => _reminderHasChanges = false);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lỗi kết nối'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _saveAutoDeposit() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final amount = double.tryParse(_autoAmountCtrl.text.trim());
      if (_autoDepositEnabled && (amount == null || amount < 500)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Số tiền tối thiểu là 500₫'), backgroundColor: Colors.red),
        );
        return;
      }
      String? cron;
      if (_autoDepositEnabled) {
        final hh = _autoTime.hour.toString().padLeft(2, '0');
        final mm = _autoTime.minute.toString().padLeft(2, '0');
        cron = _autoScheduleType == 'monthly'
            ? '${_autoDay.toString().padLeft(2, '0')} $hh:$mm'
            : '$hh:$mm';
      }
      final response = await http.put(
        Uri.parse('http://10.0.2.2:3000/api/piggy_banks/${widget.piggyBankId}/auto-deposit'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'enabled': _autoDepositEnabled, 'amount': amount, 'cron': cron}),
      );
      final resData = jsonDecode(response.body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(resData['message'] ?? 'Đã lưu!'),
        backgroundColor: response.statusCode == 200 ? Colors.green : Colors.red,
      ));
      if (response.statusCode == 200) setState(() => _autoHasChanges = false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lỗi kết nối'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _saveTarget(double amount) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final response = await http.put(
        Uri.parse('http://10.0.2.2:3000/api/piggy_banks/${widget.piggyBankId}/target'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'targetAmount': amount}),
      );
      final resData = jsonDecode(response.body);
      if (!mounted) return;
      if (response.statusCode == 200) {
        setState(() => _targetAmount = amount);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã đặt mục tiêu!'), backgroundColor: Colors.green),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(resData['message'] ?? 'Lỗi'), backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lỗi kết nối'), backgroundColor: Colors.red),
      );
    }
  }

  void _showSetTargetDialog() {
    final ctrl = TextEditingController(text: _targetAmount?.toStringAsFixed(0) ?? '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đặt mục tiêu ống heo'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Số tiền mục tiêu (₫)',
            prefixIcon: const Icon(Icons.flag, color: Colors.pink),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () {
              final val = double.tryParse(ctrl.text.trim());
              if (val == null || val < 1000) return;
              Navigator.pop(ctx);
              _saveTarget(val);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.pink, foregroundColor: Colors.white),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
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
        title: const Text('Bỏ ống heo'),
        content: TextField(
          controller: amountController,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Nhập số tiền (từ ví cá nhân)'),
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
                  content: const Text('Số tiền tối thiểu là 500₫'),
                  backgroundColor: Colors.orange.shade800,
                  behavior: SnackBarBehavior.floating,
                ));
                return;
              }
              Navigator.pop(context);
              setState(() => _isLoading = true);
              try {
                final prefs = await SharedPreferences.getInstance();
                final token = prefs.getString('token');
                final response = await http.post(
                  Uri.parse('http://10.0.2.2:3000/api/piggy_banks/${widget.piggyBankId}/add'),
                  headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
                  body: jsonEncode({'amount': double.parse(val)}),
                );
                final resData = jsonDecode(response.body);
                if (response.statusCode == 200) {
                  _balance += double.parse(val);
                  _fetchData();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bỏ ống heo thành công!'), backgroundColor: Colors.green));
                } else {
                  setState(() => _isLoading = false);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(resData['message'] ?? 'Lỗi'), backgroundColor: Colors.red));
                }
              } catch (e) {
                setState(() => _isLoading = false);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lỗi kết nối máy chủ'), backgroundColor: Colors.red));
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.pink, foregroundColor: Colors.white),
            child: const Text('Bỏ tiền'),
          ),
        ],
      ),
    );
  }

  void _showWithdrawMoneyDialog() {
    final amountController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Đập ống heo', style: TextStyle(fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Colors.pink.shade50, borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  Icon(Icons.savings_outlined, size: 16, color: Colors.pink.shade700),
                  const SizedBox(width: 6),
                  Text('Số dư heo: ${_formatCurrency(_balance)}', style: TextStyle(color: Colors.pink.shade800, fontWeight: FontWeight.w600, fontSize: 13)),
                ]),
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
                      style: TextButton.styleFrom(backgroundColor: Colors.pink.shade50, foregroundColor: Colors.pink.shade700, padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0, 32)),
                      onPressed: () { amountController.text = _balance.ceil().toString(); setDlgState(() {}); },
                      child: const Text('Tối đa', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
            ElevatedButton(
              onPressed: () {
                final val = amountController.text.trim();
                if (val.isEmpty) return;
                final parsedVal = double.tryParse(val) ?? 0;
                if (parsedVal < 500) { Navigator.pop(ctx); return; }
                Navigator.pop(ctx);
                _confirmWithdraw(val);
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
              child: const Text('Tiếp tục'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmWithdraw(String val) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận Đập heo'),
        content: Text('Bạn có chắc muốn rút ${_formatCurrency(double.parse(val))} từ ống heo này không?'),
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
                  Uri.parse('http://10.0.2.2:3000/api/piggy_banks/${widget.piggyBankId}/withdraw'),
                  headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
                  body: jsonEncode({'amount': double.parse(val)}),
                );
                final resData = jsonDecode(response.body);
                if (response.statusCode == 200) {
                  setState(() => _balance -= double.parse(val));
                  _fetchData();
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

  // ── Cards ──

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
                  const Row(children: [
                    Icon(Icons.alarm, color: Colors.pink),
                    SizedBox(width: 8),
                    Text('Nhắc nhở hàng ngày', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ]),
                  Switch(
                    value: _reminderEnabled,
                    activeThumbColor: Colors.pink,
                    onChanged: (val) => setState(() { _reminderEnabled = val; _reminderHasChanges = true; }),
                  ),
                ],
              ),
              if (_reminderEnabled) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _reminderAmountController,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() => _reminderHasChanges = true),
                  decoration: const InputDecoration(
                    labelText: 'Số tiền nhắc bỏ heo mỗi ngày (₫)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.savings_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                if (_reminderHasChanges)
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _saveReminder,
                      icon: const Icon(Icons.save),
                      label: const Text('Lưu cài đặt nhắc nhở'),
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.pink, foregroundColor: Colors.white, padding: const EdgeInsets.all(14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    ),
                  ),
              ],
              if (!_reminderEnabled)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Bật để nhận nhắc nhở bỏ tiền vào ống heo mỗi ngày lúc 8 giờ sáng.', style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                ),
            ],
          ),
        ),
      ),
    );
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
                  const Row(children: [
                    Icon(Icons.autorenew, color: Colors.pink),
                    SizedBox(width: 8),
                    Text('Tự động bỏ heo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ]),
                  Switch(
                    value: _autoDepositEnabled,
                    activeThumbColor: Colors.pink,
                    onChanged: (val) => setState(() { _autoDepositEnabled = val; _autoHasChanges = true; }),
                  ),
                ],
              ),
              if (!_autoDepositEnabled)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Bật để hệ thống tự động trích tiền từ ví cá nhân bỏ vào ống heo theo lịch cài sẵn.', style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                ),
              if (_autoDepositEnabled) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _autoAmountCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() => _autoHasChanges = true),
                  decoration: InputDecoration(
                    labelText: 'Số tiền mỗi lần bỏ heo (₫)',
                    prefixIcon: const Icon(Icons.savings, color: Colors.pink),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                // Lịch
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _autoScheduleType,
                      decoration: InputDecoration(labelText: 'Lịch', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                      items: const [
                        DropdownMenuItem(value: 'daily', child: Text('Hàng ngày')),
                        DropdownMenuItem(value: 'monthly', child: Text('Hàng tháng')),
                      ],
                      onChanged: (v) => setState(() { _autoScheduleType = v!; _autoHasChanges = true; }),
                    ),
                  ),
                  if (_autoScheduleType == 'monthly') ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _autoDay,
                        decoration: InputDecoration(labelText: 'Ngày', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                        items: List.generate(28, (i) => DropdownMenuItem(value: i + 1, child: Text('Ngày ${i + 1}'))),
                        onChanged: (v) => setState(() { _autoDay = v!; _autoHasChanges = true; }),
                      ),
                    ),
                  ],
                ]),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.access_time, color: Colors.pink),
                  title: Text('Giờ thực hiện: ${_autoTime.hour.toString().padLeft(2, '0')}:${_autoTime.minute.toString().padLeft(2, '0')}'),
                  trailing: TextButton(
                    onPressed: () async {
                      final picked = await showTimePicker(context: context, initialTime: _autoTime);
                      if (picked != null) setState(() { _autoTime = picked; _autoHasChanges = true; });
                    },
                    child: const Text('Chọn giờ'),
                  ),
                ),
                if (_autoHasChanges)
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _saveAutoDeposit,
                      icon: const Icon(Icons.save),
                      label: const Text('Lưu cài đặt tự động'),
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.pink, foregroundColor: Colors.white, padding: const EdgeInsets.all(14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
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
          leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.pop(context, true)),
          title: Text(widget.piggyBankName),
          elevation: 0,
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator(color: Colors.pink))
            : CustomScrollView(
                slivers: [
                  // ── Header Card ──
                  SliverToBoxAdapter(
                    child: Container(
                      margin: const EdgeInsets.all(15),
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [Colors.pink.shade400, Colors.pink.shade300], begin: Alignment.topLeft, end: Alignment.bottomRight),
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [BoxShadow(color: Colors.pink.shade200, blurRadius: 12, offset: const Offset(0, 6))],
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const SizedBox(width: 24), // Dummy để cân giữa
                              const Text('Tổng số dư ống heo', style: TextStyle(color: Colors.white70, fontSize: 14)),
                              InkWell(
                                onTap: _showSetTargetDialog,
                                child: const Padding(
                                  padding: EdgeInsets.all(4.0),
                                  child: Icon(Icons.edit, color: Colors.white70, size: 18),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(_formatCurrency(_balance), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold, color: Colors.white)),
                          if (_targetAmount != null) ...[
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: (_balance / _targetAmount!).clamp(0.0, 1.0),
                                minHeight: 6,
                                backgroundColor: Colors.white24,
                                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(_balance >= _targetAmount! ? '🎉 Mục tiêu đã đạt!' : 'Còn ${_formatCurrency(_targetAmount! - _balance)} nữa (${((_balance / _targetAmount!).clamp(0.0, 1.0) * 100).toStringAsFixed(1)}%)', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
                                Text('Mục tiêu: ${_formatCurrency(_targetAmount!)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                              ],
                            ),
                          ] else ...[
                            const SizedBox(height: 6),
                            InkWell(
                              onTap: _showSetTargetDialog,
                              child: const Text('Chưa đặt mục tiêu. Nhấn để thiết lập', style: TextStyle(color: Colors.white, fontSize: 12, decoration: TextDecoration.underline)),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ElevatedButton.icon(
                                onPressed: _showAddMoneyDialog,
                                icon: const Icon(Icons.savings, size: 18),
                                label: const Text('+ Bỏ tiền'),
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.pink.shade400),
                              ),
                              const SizedBox(width: 10),
                              ElevatedButton.icon(
                                onPressed: _showWithdrawMoneyDialog,
                                icon: const Icon(Icons.broken_image, size: 18),
                                label: const Text('- Đập heo'),
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.redAccent),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ── Nhắc nhở ──
                  SliverToBoxAdapter(child: _buildReminderCard()),

                  // ── Tự động bỏ heo ──
                  SliverToBoxAdapter(child: _buildAutoDepositCard()),

                  // ── Header giao dịch ──
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Giao dịch', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          DropdownButton<String>(
                            value: _filter,
                            onChanged: (val) { if (val != null) { setState(() => _filter = val); _fetchData(); } },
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

                  // ── Danh sách giao dịch ──
                  if (_transactions.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: Text('Chưa có giao dịch nào.', style: TextStyle(color: Colors.grey))),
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
                              leading: CircleAvatar(
                                backgroundColor: isIncome ? Colors.green.shade50 : Colors.red.shade50,
                                child: Icon(isIncome ? Icons.savings : Icons.broken_image, color: isIncome ? Colors.green : Colors.red),
                              ),
                              title: Text(isIncome ? 'Bỏ ống heo' : 'Rút tiền (Đập heo)'),
                              subtitle: Text(dateStr),
                              trailing: Text('${isIncome ? '+' : '-'} ${_formatCurrency(amount)}', style: TextStyle(color: isIncome ? Colors.green : Colors.red, fontWeight: FontWeight.bold)),
                            ),
                          );
                        },
                        childCount: _transactions.length,
                      ),
                    ),

                  const SliverToBoxAdapter(child: SizedBox(height: 30)),
                ],
              ),
      ),
    );
  }
}
