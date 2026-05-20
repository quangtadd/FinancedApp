import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

const String _baseUrl = 'http://10.0.2.2:3000/api/debts';

class DebtDetailScreen extends StatefulWidget {
  final int debtId;
  const DebtDetailScreen({super.key, required this.debtId});

  @override
  _DebtDetailScreenState createState() => _DebtDetailScreenState();
}

class _DebtDetailScreenState extends State<DebtDetailScreen> {
  bool _isLoading = true;
  Map<String, dynamic>? _debt;

  @override
  void initState() {
    super.initState();
    _fetchDetail();
  }

  Future<String?> _getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<void> _fetchDetail() async {
    setState(() => _isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.get(
        Uri.parse('$_baseUrl/${widget.debtId}'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() => _debt = data['data']);
      }
    } catch (e) {
      debugPrint('Error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _formatCurrency(dynamic amount) {
    if (amount == null) return '0đ';
    return NumberFormat.currency(
      locale: 'vi_VN',
      symbol: 'đ',
    ).format(double.parse(amount.toString()));
  }

  void _showRepayDialog() {
    if (_debt == null) return;

    final isLend = _debt!['type'] == 'LEND';
    final remaining = double.parse(_debt!['remainingAmount'].toString());

    final amountController = TextEditingController(
      text: remaining.toInt().toString(),
    );
    final noteController = TextEditingController();
    bool addToWallet = true;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: Text(isLend ? 'Thu nợ' : 'Trả nợ'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Số tiền',
                    suffixText: 'VND',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú (tuỳ chọn)',
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  title: Text(isLend ? 'Cộng tiền vào ví' : 'Trừ tiền khỏi ví'),
                  contentPadding: EdgeInsets.zero,
                  value: addToWallet,
                  onChanged: (val) => setStateDialog(() => addToWallet = val),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Huỷ', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: () async {
                final amount =
                    double.tryParse(
                      amountController.text.replaceAll(RegExp(r'[^0-9]'), ''),
                    ) ??
                    0;
                if (amount <= 0 || amount > remaining) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Số tiền không hợp lệ!')),
                  );
                  return;
                }

                Navigator.pop(context); // close dialog
                _submitRepay(amount, noteController.text.trim(), addToWallet);
              },
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitRepay(
    double amount,
    String note,
    bool addToWallet,
  ) async {
    setState(() => _isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.post(
        Uri.parse('$_baseUrl/${widget.debtId}/repay'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'amount': amount,
          'note': note,
          'addToWallet': addToWallet,
        }),
      );

      if (response.statusCode == 200) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Ghi nhận thành công!')));
        _fetchDetail();
      } else {
        final data = jsonDecode(response.body);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? 'Có lỗi xảy ra')),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Lỗi mạng: $e')));
      setState(() => _isLoading = false);
    }
  }

  Future<void> _remindDebt() async {
    setState(() => _isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.post(
        Uri.parse('$_baseUrl/${widget.debtId}/remind'),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã gửi thông báo nhắc nợ!')),
        );
      } else {
        final data = jsonDecode(response.body);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? 'Có lỗi xảy ra')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Lỗi mạng: $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _acceptDebt() async {
    setState(() => _isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.post(
        Uri.parse('$_baseUrl/${widget.debtId}/accept'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Đã chấp nhận khoản nợ!')));
        _fetchDetail();
      } else {
        final data = jsonDecode(response.body);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? 'Có lỗi xảy ra')),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Lỗi mạng: $e')));
      setState(() => _isLoading = false);
    }
  }

  Future<void> _rejectDebt() async {
    setState(() => _isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.post(
        Uri.parse('$_baseUrl/${widget.debtId}/reject'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Đã từ chối khoản nợ!')));
        _fetchDetail();
      } else {
        final data = jsonDecode(response.body);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? 'Có lỗi xảy ra')),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Lỗi mạng: $e')));
      setState(() => _isLoading = false);
    }
  }

  Future<void> _acceptRepayment(int requestId) async {
    setState(() => _isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.post(
        Uri.parse('$_baseUrl/repayments/$requestId/accept'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã chấp nhận yêu cầu thanh toán!')),
        );
        _fetchDetail();
      } else {
        final data = jsonDecode(response.body);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? 'Có lỗi xảy ra')),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Lỗi mạng: $e')));
      setState(() => _isLoading = false);
    }
  }

  Future<void> _rejectRepayment(int requestId) async {
    setState(() => _isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.post(
        Uri.parse('$_baseUrl/repayments/$requestId/reject'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã từ chối yêu cầu thanh toán!')),
        );
        _fetchDetail();
      } else {
        final data = jsonDecode(response.body);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? 'Có lỗi xảy ra')),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Lỗi mạng: $e')));
      setState(() => _isLoading = false);
    }
  }

  Future<void> _deleteDebt() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa sổ nợ?'),
        content: const Text(
          'Khoản nợ này chỉ có thể xóa khi đã được thanh toán xong hoàn toàn (hoặc bị đối tác từ chối). Bạn có chắc muốn xóa không?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Không', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.delete(
        Uri.parse('$_baseUrl/${widget.debtId}'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200) {
        if (!mounted) return;
        Navigator.pop(context, true);
      } else {
        final data = jsonDecode(response.body);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? 'Không thể xóa')),
        );
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Lỗi mạng: $e')));
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _debt == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_debt == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Lỗi')),
        body: const Center(child: Text('Không tìm thấy thông tin')),
      );
    }

    final isLend = _debt!['type'] == 'LEND';
    final total = double.parse(_debt!['totalAmount'].toString());
    final remaining = double.parse(_debt!['remainingAmount'].toString());
    final isCompleted = _debt!['status'] == 'COMPLETED';
    final progress = total > 0 ? (total - remaining) / total : 0.0;
    final txs = _debt!['transactions'] as List<dynamic>? ?? [];

    return Scaffold(
      appBar: AppBar(
        title: Text(isLend ? 'Chi tiết cho vay' : 'Chi tiết đi vay'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.red),
            onPressed: _deleteDebt,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchDetail,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isLend
                        ? [Colors.blue.shade400, Colors.blue.shade800]
                        : [Colors.red.shade400, Colors.red.shade800],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: (isLend ? Colors.blue : Colors.red).withOpacity(
                        0.3,
                      ),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Text(
                      _debt!['counterpartyName'] ?? '',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_debt!['description'] != null &&
                        _debt!['description'].toString().isNotEmpty)
                      Text(
                        _debt!['description'],
                        style: const TextStyle(color: Colors.white70),
                      ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Cần thanh toán',
                              style: TextStyle(color: Colors.white70),
                            ),
                            Text(
                              _formatCurrency(remaining),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        if (isCompleted)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'ĐÃ XONG',
                              style: TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: progress,
                        backgroundColor: Colors.white.withOpacity(0.3),
                        color: Colors.white,
                        minHeight: 8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Đã trả: ${(progress * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(color: Colors.white),
                        ),
                        Text(
                          'Tổng: ${_formatCurrency(total)}',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              if (_debt!['status'] == 'WAITING_ACCEPTANCE')
                if (_debt!['id'] > (_debt!['linkedDebtId'] ?? 0))
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _rejectDebt,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          child: const Text(
                            'Từ chối',
                            style: TextStyle(color: Colors.white, fontSize: 16),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _acceptDebt,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          child: const Text(
                            'Chấp nhận',
                            style: TextStyle(color: Colors.white, fontSize: 16),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  const Center(
                    child: Text(
                      'Đang chờ đối tác xác nhận...',
                      style: TextStyle(
                        color: Colors.orange,
                        fontSize: 16,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  )
              else if (_debt!['status'] == 'REJECTED')
                const Center(
                  child: Text(
                    'Khoản nợ đã bị từ chối.',
                    style: TextStyle(
                      color: Colors.red,
                      fontSize: 16,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                )
              else if (!isCompleted)
                if (isLend && _debt!['linkedDebtId'] != null)
                  ElevatedButton.icon(
                    onPressed: _remindDebt,
                    icon: const Icon(
                      Icons.notifications_active,
                      color: Colors.white,
                    ),
                    label: const Text(
                      'Nhắc trả nợ',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  )
                else
                  ElevatedButton.icon(
                    onPressed: _showRepayDialog,
                    icon: const Icon(Icons.payment, color: Colors.white),
                    label: Text(
                      isLend ? 'Thu nợ' : 'Trả nợ',
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isLend ? Colors.blue : Colors.red,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),

              const SizedBox(height: 32),
              if (_debt!['repaymentRequests'] != null &&
                  (_debt!['repaymentRequests'] as List).isNotEmpty) ...[
                const Text(
                  'Yêu cầu thanh toán',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                ...(_debt!['repaymentRequests'] as List).map((req) {
                  final reqAmount = double.parse(req['amount'].toString());
                  final isPending = req['status'] == 'PENDING';
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: isPending ? Colors.orange : Colors.transparent,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Yêu cầu thanh toán',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                _formatCurrency(reqAmount),
                                style: TextStyle(
                                  color: Colors.orange,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            req['note'] ?? 'Đề nghị ghi nhận trả nợ',
                            style: const TextStyle(color: Colors.grey),
                          ),
                          const SizedBox(height: 8),
                          if (isPending)
                            if (isLend)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton(
                                    onPressed: () =>
                                        _rejectRepayment(req['id']),
                                    child: const Text(
                                      'Từ chối',
                                      style: TextStyle(color: Colors.red),
                                    ),
                                  ),
                                  ElevatedButton(
                                    onPressed: () =>
                                        _acceptRepayment(req['id']),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.green,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                      ),
                                    ),
                                    child: const Text(
                                      'Chấp nhận',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                  ),
                                ],
                              )
                            else
                              const Align(
                                alignment: Alignment.centerRight,
                                child: Text(
                                  'Đang chờ duyệt...',
                                  style: TextStyle(
                                    color: Colors.orange,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              )
                          else
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                req['status'] == 'ACCEPTED'
                                    ? 'Đã được duyệt'
                                    : 'Bị từ chối',
                                style: TextStyle(
                                  color: req['status'] == 'ACCEPTED'
                                      ? Colors.green
                                      : Colors.red,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 24),
              ],
              const Text(
                'Lịch sử giao dịch',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),

              if (txs.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(20.0),
                    child: Text(
                      'Chưa có giao dịch nào',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                )
              else
                ...txs.map((tx) {
                  final amount = double.parse(tx['amount'].toString());
                  final isIncome = tx['type'] == 'INCOME';
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: isIncome
                            ? Colors.green.withOpacity(0.1)
                            : Colors.red.withOpacity(0.1),
                        child: Icon(
                          isIncome ? Icons.add : Icons.remove,
                          color: isIncome ? Colors.green : Colors.red,
                        ),
                      ),
                      title: Text(tx['note'] ?? 'Thanh toán'),
                      subtitle: Text(
                        DateFormat(
                          'dd/MM/yyyy HH:mm',
                        ).format(DateTime.parse(tx['transactionDate'])),
                      ),
                      trailing: Text(
                        '${isIncome ? '+' : '-'}${_formatCurrency(amount)}',
                        style: TextStyle(
                          color: isIncome ? Colors.green : Colors.red,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}
