import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

import 'add_debt_screen.dart';
import 'debt_detail_screen.dart';

const String _baseUrl = 'http://10.0.2.2:3000/api/debts';

class DebtScreen extends StatefulWidget {
  const DebtScreen({super.key});

  @override
  _DebtScreenState createState() => _DebtScreenState();
}

class _DebtScreenState extends State<DebtScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isLoading = true;
  List<dynamic> _lendList = [];
  List<dynamic> _borrowList = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _fetchDebts();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<String?> _getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<void> _fetchDebts() async {
    setState(() => _isLoading = true);
    try {
      final token = await _getToken();
      final response = await http.get(
        Uri.parse(_baseUrl),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          _lendList = data['data']['lend'] ?? [];
          _borrowList = data['data']['borrow'] ?? [];
        });
      }
    } catch (e) {
      debugPrint('Error fetching debts: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _formatCurrency(dynamic amount) {
    return NumberFormat.currency(locale: 'vi_VN', symbol: 'đ').format(double.parse(amount.toString()));
  }

  Widget _buildDebtList(List<dynamic> list, bool isLend) {
    if (list.isEmpty) {
      return const Center(child: Text('Chưa có khoản vay nợ nào.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final item = list[index];
        final total = double.parse(item['totalAmount'].toString());
        final remaining = double.parse(item['remainingAmount'].toString());
        final isCompleted = item['status'] == 'COMPLETED';
        final progress = total > 0 ? (total - remaining) / total : 0.0;

        return Card(
          elevation: 2,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              final result = await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => DebtDetailScreen(debtId: item['id'])),
              );
              if (result == true) {
                _fetchDebts();
              }
            },
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: isLend ? Colors.blue.withOpacity(0.1) : Colors.red.withOpacity(0.1),
                            child: Icon(
                              isLend ? Icons.arrow_outward : Icons.call_received,
                              color: isLend ? Colors.blue : Colors.red,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            item['counterpartyName'] ?? 'Không tên',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      if (isCompleted)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.green.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('Đã xong', style: TextStyle(color: Colors.green, fontSize: 12, fontWeight: FontWeight.bold)),
                        )
                      else if (item['status'] == 'WAITING_ACCEPTANCE')
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.orange.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('Chờ xác nhận', style: TextStyle(color: Colors.orange, fontSize: 12, fontWeight: FontWeight.bold)),
                        )
                      else if (item['status'] == 'REJECTED')
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.red.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('Bị từ chối', style: TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.bold)),
                        )
                      else
                        Text(
                          _formatCurrency(remaining),
                          style: TextStyle(
                            color: isLend ? Colors.green : Colors.red,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Tổng: ${_formatCurrency(total)}', style: const TextStyle(color: Colors.grey, fontSize: 13)),
                      if (item['dueDate'] != null)
                        Text('Hạn: ${DateFormat('dd/MM/yyyy').format(DateTime.parse(item['dueDate']))}', style: const TextStyle(color: Colors.grey, fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: progress,
                    backgroundColor: Colors.grey.withOpacity(0.2),
                    color: isCompleted ? Colors.green : (isLend ? Colors.blue : Colors.red),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    double totalLend = _lendList.where((d) => d['status'] != 'COMPLETED').fold(0.0, (s, d) => s + double.parse(d['remainingAmount'].toString()));
    double totalBorrow = _borrowList.where((d) => d['status'] != 'COMPLETED').fold(0.0, (s, d) => s + double.parse(d['remainingAmount'].toString()));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sổ nợ', style: TextStyle(fontWeight: FontWeight.bold)),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.blueAccent,
          tabs: const [
            Tab(text: 'Cho vay'),
            Tab(text: 'Đi vay'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Header summary
                Container(
                  padding: const EdgeInsets.all(16),
                  color: Theme.of(context).cardColor,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            const Text('Người khác nợ tôi', style: TextStyle(color: Colors.grey, fontSize: 13)),
                            const SizedBox(height: 4),
                            Text(_formatCurrency(totalLend), style: const TextStyle(color: Colors.green, fontSize: 16, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                      Container(width: 1, height: 40, color: Colors.grey.withOpacity(0.2)),
                      Expanded(
                        child: Column(
                          children: [
                            const Text('Tôi nợ người khác', style: TextStyle(color: Colors.grey, fontSize: 13)),
                            const SizedBox(height: 4),
                            Text(_formatCurrency(totalBorrow), style: const TextStyle(color: Colors.red, fontSize: 16, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      RefreshIndicator(
                        onRefresh: _fetchDebts,
                        child: _buildDebtList(_lendList, true),
                      ),
                      RefreshIndicator(
                        onRefresh: _fetchDebts,
                        child: _buildDebtList(_borrowList, false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final result = await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AddDebtScreen()),
          );
          if (result == true) {
            _fetchDebts();
          }
        },
        icon: const Icon(Icons.add),
        label: const Text('Ghi sổ'),
      ),
    );
  }
}
