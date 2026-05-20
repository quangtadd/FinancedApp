import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'add_bill_screen.dart';
import 'bill_detail_screen.dart';

const String _baseUrl = 'http://10.0.2.2:3000/api';

class BillScreen extends StatefulWidget {
  const BillScreen({super.key});

  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isLoading = true;
  List<dynamic> _createdBills = [];
  List<dynamic> _participatingBills = [];
  final _currencyFormat = NumberFormat('#,###', 'vi_VN');

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _fetchBills();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetchBills() async {
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final res = await http.get(
        Uri.parse('$_baseUrl/bills'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body)['data'];
        if (mounted) {
          setState(() {
            _createdBills = data['created'] ?? [];
            _participatingBills = data['participating'] ?? [];
          });
        }
      }
    } catch (e) {
      debugPrint('Lỗi fetch bills: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _deleteBill(int billId, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa hóa đơn'),
        content: Text('Bạn có chắc muốn xóa hóa đơn "$name"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final res = await http.delete(
      Uri.parse('$_baseUrl/bills/$billId'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (!mounted) return;
    final data = jsonDecode(res.body);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          data['message'] ?? (res.statusCode == 200 ? 'Đã xóa!' : 'Lỗi xóa!'),
        ),
        backgroundColor: res.statusCode == 200 ? Colors.green : Colors.red,
      ),
    );
    if (res.statusCode == 200) _fetchBills();
  }

  String _formatAmount(dynamic amt) {
    final v = double.tryParse(amt.toString()) ?? 0;
    return '${_currencyFormat.format(v.round())} ₫';
  }

  String _formatDate(String? iso) {
    if (iso == null) return '';
    try {
      final d = DateTime.parse(iso).toLocal();
      return DateFormat('dd/MM/yyyy').format(d);
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primaryColor = Colors.deepPurple;

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF121212)
          : const Color(0xFFF5F5FA),
      appBar: AppBar(
        title: const Text(
          'Chia tiền hóa đơn',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold),
          tabs: [
            Tab(text: 'Tôi tạo (${_createdBills.length})'),
            Tab(text: 'Tôi tham gia (${_participatingBills.length})'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final result = await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AddBillScreen()),
          );
          if (result == true) _fetchBills();
        },
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text(
          'Tạo hóa đơn',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _fetchBills,
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildBillList(_createdBills, isDark, isCreator: true),
                  _buildBillList(_participatingBills, isDark, isCreator: false),
                ],
              ),
            ),
    );
  }

  Widget _buildBillList(
    List<dynamic> bills,
    bool isDark, {
    required bool isCreator,
  }) {
    if (bills.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 64,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 16),
            Text(
              isCreator
                  ? 'Bạn chưa tạo hóa đơn nào.\nBấm + để tạo ngay!'
                  : 'Bạn chưa được mời vào hóa đơn nào.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade500, fontSize: 15),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: bills.length,
      itemBuilder: (_, i) =>
          _buildBillCard(bills[i], isDark, isCreator: isCreator),
    );
  }

  Widget _buildBillCard(dynamic bill, bool isDark, {required bool isCreator}) {
    final participants = (bill['participants'] as List? ?? []);
    final totalAmount = double.tryParse(bill['totalAmount'].toString()) ?? 0;
    final paidCount = participants
        .where((p) => p['isPaid'] == true && p['userId'] != bill['creatorId'])
        .length;
    final totalParticipants = participants
        .where((p) => p['userId'] != bill['creatorId'])
        .length;
    final progress = totalParticipants > 0
        ? paidCount / totalParticipants
        : 0.0;
    final isFullyPaid = totalParticipants > 0 && paidCount == totalParticipants;

    final methodLabels = {
      'EQUAL': '⚖️ Chia đều',
      'EXACT': '✏️ Số cụ thể',
      'PERCENTAGE': '📊 Tỷ lệ %',
    };
    final methodLabel =
        methodLabels[bill['splitMethod']] ?? bill['splitMethod'];

    return GestureDetector(
      onTap: () async {
        final result = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => BillDetailScreen(billId: bill['id'] as int),
          ),
        );
        if (result == true) _fetchBills();
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.07),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isFullyPaid
                      ? [Colors.green.shade600, Colors.teal.shade400]
                      : [Colors.deepPurple.shade700, Colors.indigo.shade500],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bill['name'] ?? '',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_formatDate(bill['createdAt'])} · $methodLabel',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      isFullyPaid
                          ? '✅ Xong'
                          : '$paidCount/$totalParticipants đã xác nhận',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Tổng tiền & progress
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Tổng hóa đơn',
                            style: TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                          Text(
                            _formatAmount(totalAmount),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text(
                            'Số người',
                            style: TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                          Text(
                            '${participants.length} người',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Progress bar
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      backgroundColor: Colors.grey.shade200,
                      valueColor: AlwaysStoppedAnimation(
                        isFullyPaid ? Colors.green : Colors.deepPurple,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Danh sách participants rút gọn
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children:
                        participants.take(4).map<Widget>((p) {
                          final paid = p['isPaid'] == true;
                          final name = (p['displayName'] ?? '?').toString();
                          final initial = name.isNotEmpty
                              ? name[0].toUpperCase()
                              : '?';
                          return Tooltip(
                            message:
                                '$name: ${_formatAmount(p['amountOwed'])} ${paid ? '(Đã xác nhận)' : '(Chờ)'}',
                            child: CircleAvatar(
                              radius: 16,
                              backgroundColor: paid
                                  ? Colors.green.shade100
                                  : Colors.deepPurple.shade100,
                              child: Text(
                                initial,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: paid
                                      ? Colors.green.shade700
                                      : Colors.deepPurple.shade700,
                                ),
                              ),
                            ),
                          );
                        }).toList()..addAll(
                          participants.length > 4
                              ? [
                                  Text(
                                    '+${participants.length - 4}',
                                    style: TextStyle(
                                      color: Colors.grey.shade500,
                                      fontSize: 12,
                                    ),
                                  ),
                                ]
                              : [],
                        ),
                  ),

                  if (isCreator) ...[
                    const SizedBox(height: 12),
                    Builder(
                      builder: (_) {
                        // Bill có khoản nợ chưa hoàn thành?
                        final hasActiveDebt = participants.any(
                          (p) =>
                              p['userId'] != bill['creatorId'] &&
                              p['debtId'] != null &&
                              p['isPaid'] != true,
                        );

                        return Align(
                          alignment: Alignment.centerRight,
                          child: hasActiveDebt
                              ? Tooltip(
                                  message:
                                      'Không thể xóa khi còn khoản nợ chưa hoàn thành',
                                  triggerMode: TooltipTriggerMode.tap,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.lock_outline,
                                        size: 16,
                                        color: Colors.grey.shade400,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Không thể xóa',
                                        style: TextStyle(
                                          color: Colors.grey.shade400,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : TextButton.icon(
                                  onPressed: () =>
                                      _deleteBill(bill['id'], bill['name']),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                    color: Colors.red,
                                  ),
                                  label: const Text(
                                    'Xóa',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ), // close GestureDetector child Container
    ); // close GestureDetector
  }
}
