import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'debt_detail_screen.dart';

const String _billDetailBaseUrl = 'http://10.0.2.2:3000/api';

class BillDetailScreen extends StatefulWidget {
  final int billId;
  const BillDetailScreen({super.key, required this.billId});

  @override
  State<BillDetailScreen> createState() => _BillDetailScreenState();
}

class _BillDetailScreenState extends State<BillDetailScreen> {
  bool _isLoading = true;
  Map<String, dynamic>? _bill;
  int? _myUserId;
  final _currencyFormat = NumberFormat('#,###', 'vi_VN');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      _myUserId = prefs.getInt('userId');

      final res = await http.get(
        Uri.parse('$_billDetailBaseUrl/bills/${widget.billId}'),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body)['data'];
        if (mounted) setState(() => _bill = data);
      }
    } catch (e) {
      debugPrint('Lỗi fetch bill detail: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _formatAmount(dynamic amt) {
    final v = double.tryParse(amt.toString()) ?? 0;
    return '${_currencyFormat.format(v.round())} ₫';
  }

  String _formatDate(String? iso) {
    if (iso == null) return '';
    try {
      final d = DateTime.parse(iso).toLocal();
      return DateFormat('dd/MM/yyyy HH:mm').format(d);
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chi tiết hóa đơn')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_bill == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chi tiết hóa đơn')),
        body: const Center(child: Text('Không tìm thấy hóa đơn')),
      );
    }

    final bill = _bill!;
    final participants = (bill['participants'] as List? ?? []);
    final summary = bill['summary'] as Map<String, dynamic>? ?? {};
    final creatorId = bill['creatorId'] as int?;
    final isCreator = _myUserId == creatorId;
    final totalAmount = double.tryParse(bill['totalAmount'].toString()) ?? 0;
    final totalPaid = double.tryParse(summary['totalPaid']?.toString() ?? '0') ?? 0;
    final totalRemaining = double.tryParse(summary['totalRemaining']?.toString() ?? '0') ?? 0;
    final methodLabels = {
      'EQUAL': '⚖️ Chia đều',
      'EXACT': '✏️ Số tiền cụ thể',
      'PERCENTAGE': '📊 Theo tỷ lệ %'
    };
    final methodLabel = methodLabels[bill['splitMethod']] ?? bill['splitMethod'];

    // Tìm phần của tôi trong bill
    final myEntry = participants.firstWhere(
      (p) => p['userId'] == _myUserId,
      orElse: () => null,
    );
    final myDebtId = myEntry?['debtId'] as int?;
    final myIsPaid = myEntry?['isPaid'] == true;
    final myAmount = myEntry != null
        ? double.tryParse(myEntry['amountOwed'].toString()) ?? 0
        : 0.0;

    // Số người đã xác nhận (không tính creator)
    final nonCreatorParticipants = participants.where((p) => p['userId'] != creatorId).toList();
    final paidCount = nonCreatorParticipants.where((p) => p['isPaid'] == true).length;
    final totalNonCreator = nonCreatorParticipants.length;
    final progress = totalNonCreator > 0 ? paidCount / totalNonCreator : 0.0;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF5F5FA),
      body: RefreshIndicator(
        onRefresh: _load,
        color: Colors.deepPurple,
        child: CustomScrollView(
        slivers: [
          // ── SliverAppBar với gradient ──
          SliverAppBar(
            expandedHeight: 180,
            pinned: true,
            backgroundColor: Colors.deepPurple,
            foregroundColor: Colors.white,
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: paidCount == totalNonCreator && totalNonCreator > 0
                        ? [Colors.green.shade700, Colors.teal.shade400]
                        : [Colors.deepPurple.shade800, Colors.indigo.shade500],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(20, 90, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      bill['name'] ?? '',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_formatDate(bill['createdAt'])} · $methodLabel',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Thống kê tổng quan ──
                  Row(
                    children: [
                      _buildStatCard(
                        isDark: isDark,
                        label: 'Tổng hóa đơn',
                        value: _formatAmount(totalAmount),
                        color: Colors.deepPurple,
                        icon: Icons.receipt_long,
                      ),
                      const SizedBox(width: 12),
                      _buildStatCard(
                        isDark: isDark,
                        label: 'Đã xác nhận',
                        value: _formatAmount(totalPaid),
                        color: Colors.green,
                        icon: Icons.check_circle_outline,
                      ),
                      const SizedBox(width: 12),
                      _buildStatCard(
                        isDark: isDark,
                        label: 'Còn lại',
                        value: _formatAmount(totalRemaining),
                        color: Colors.orange,
                        icon: Icons.pending_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // ── Progress bar ──
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 8, offset: const Offset(0, 3))
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Tiến độ xác nhận',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            Text('$paidCount/$totalNonCreator người',
                                style: TextStyle(
                                    color: Colors.deepPurple.shade400,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 8,
                            backgroundColor: Colors.grey.shade200,
                            valueColor: AlwaysStoppedAnimation(
                              paidCount == totalNonCreator && totalNonCreator > 0
                                  ? Colors.green
                                  : Colors.deepPurple,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Banner "Phần của tôi" (nếu là participant, không phải creator) ──
                  if (!isCreator && myEntry != null) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: myIsPaid
                              ? [Colors.green.shade600, Colors.teal.shade400]
                              : [Colors.deepPurple.shade600, Colors.indigo.shade400],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.deepPurple.withOpacity(0.3),
                              blurRadius: 12,
                              offset: const Offset(0, 4))
                        ],
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.account_circle, color: Colors.white, size: 36),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Phần của bạn',
                                    style: TextStyle(
                                        color: Colors.white70, fontSize: 12)),
                                Text(
                                  _formatAmount(myAmount),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  myIsPaid ? '✅ Đã xác nhận' : '⏳ Chờ xác nhận trong Sổ nợ',
                                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          // Nút đi tới Sổ nợ để Accept/Reject
                          if (!myIsPaid && myDebtId != null)
                            ElevatedButton(
                              onPressed: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => DebtDetailScreen(debtId: myDebtId),
                                  ),
                                );
                                _load(); // Reload sau khi quay lại
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.deepPurple,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                              ),
                              child: const Text('Xác nhận',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // ── Danh sách tất cả participants ──
                  Text('Danh sách người tham gia',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: isDark ? Colors.white : Colors.black87)),
                  const SizedBox(height: 10),
                  ...participants.map((p) {
                    final isMe = p['userId'] == _myUserId;
                    final isThisCreator = p['userId'] == creatorId;
                    final paid = p['isPaid'] == true;
                    final name = (p['displayName'] ?? '?').toString();
                    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
                    final amount = double.tryParse(p['amountOwed'].toString()) ?? 0;

                    Color statusColor;
                    String statusText;
                    IconData statusIcon;
                    if (isThisCreator) {
                      statusColor = Colors.blue;
                      statusText = 'Người tạo (đã trả)';
                      statusIcon = Icons.star;
                    } else if (paid) {
                      statusColor = Colors.green;
                      statusText = 'Đã xác nhận';
                      statusIcon = Icons.check_circle;
                    } else {
                      statusColor = Colors.orange;
                      statusText = 'Chờ xác nhận';
                      statusIcon = Icons.pending;
                    }

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: isMe
                            ? Border.all(color: Colors.deepPurple.shade300, width: 1.5)
                            : Border.all(color: Colors.transparent),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.black.withOpacity(0.04),
                              blurRadius: 6,
                              offset: const Offset(0, 2))
                        ],
                      ),
                      child: Row(
                        children: [
                          // Avatar
                          Stack(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: isThisCreator
                                    ? Colors.blue.shade100
                                    : (paid ? Colors.green.shade100 : Colors.orange.shade100),
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: isThisCreator
                                          ? Colors.blue.shade700
                                          : (paid ? Colors.green.shade700 : Colors.orange.shade700)),
                                ),
                              ),
                              if (isMe)
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: const BoxDecoration(
                                        color: Colors.deepPurple, shape: BoxShape.circle),
                                    child: const Icon(Icons.person, color: Colors.white, size: 10),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(width: 12),

                          // Tên + trạng thái
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold, fontSize: 14),
                                    ),
                                    if (isMe) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.deepPurple.shade100,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text('Bạn',
                                            style: TextStyle(
                                                fontSize: 10,
                                                color: Colors.deepPurple.shade700,
                                                fontWeight: FontWeight.bold)),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    Icon(statusIcon, size: 13, color: statusColor),
                                    const SizedBox(width: 4),
                                    Text(statusText,
                                        style: TextStyle(
                                            fontSize: 12, color: statusColor)),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // Số tiền
                          Text(
                            _formatAmount(amount),
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: paid || isThisCreator
                                    ? Colors.green.shade700
                                    : Colors.orange.shade700),
                          ),
                        ],
                      ),
                    );
                  }),

                  // Ghi chú
                  if ((bill['description'] ?? '').toString().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.grey.shade800 : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.notes, color: Colors.grey, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(bill['description'].toString(),
                                style: const TextStyle(color: Colors.grey)),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ],
        ), // close CustomScrollView
      ), // close RefreshIndicator
    );
  }

  Widget _buildStatCard({
    required bool isDark,
    required String label,
    required String value,
    required Color color,
    required IconData icon,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 6, offset: const Offset(0, 2))
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(height: 6),
            Text(value,
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 13, color: color),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(label,
                style: const TextStyle(color: Colors.grey, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}
