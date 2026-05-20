import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key});

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  bool _isLoading = true;
  List<dynamic> _budgets = [];
  List<dynamic> _categories = [];

  @override
  void initState() {
    super.initState();
    _fetchAll();
  }

  Future<void> _fetchAll() async {
    setState(() => _isLoading = true);
    await Future.wait([_fetchBudgets(), _fetchCategories()]);
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _fetchBudgets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final res = await http.get(
        Uri.parse('http://10.0.2.2:3000/api/budgets'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200) {
        _budgets = jsonDecode(res.body)['data'] ?? [];
      }
    } catch (_) {}
  }

  Future<void> _fetchCategories() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final res = await http.get(
        Uri.parse('http://10.0.2.2:3000/api/budgets/categories'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200) {
        _categories = jsonDecode(res.body)['data'] ?? [];
      }
    } catch (_) {}
  }

  String _formatCurrency(double amount) {
    return '${amount.toStringAsFixed(0).replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]}.',
        )} ₫';
  }

  void _showSetBudgetDialog({Map<String, dynamic>? existing}) {
    String? selectedCategoryName = existing?['category']?['name'];
    final amountCtrl = TextEditingController(
      text: existing != null ? existing['amount'].toStringAsFixed(0) : '',
    );

    // Danh sách tên danh mục chưa có ngân sách (trừ category đang edit)
    final budgetedNames = _budgets
        .where((b) => b['category']?['name'] != selectedCategoryName)
        .map((b) => b['category']?['name'] as String?)
        .whereType<String>()
        .toSet();

    final availableCategories = _categories
        .where((c) => !budgetedNames.contains(c['name']))
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            existing != null ? 'Chỉnh sửa ngân sách' : 'Thêm ngân sách mới',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (existing == null) ...[
                DropdownButtonFormField<String>(
                  initialValue: selectedCategoryName,
                  decoration: InputDecoration(
                    labelText: 'Danh mục chi tiêu',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    prefixIcon: const Icon(Icons.category_outlined),
                  ),
                  items: [
                    ...availableCategories.map((c) => DropdownMenuItem<String>(
                          value: c['name'] as String,
                          child: Text(c['name']),
                        )),
                    const DropdownMenuItem<String>(
                      value: '__new__',
                      child: Row(children: [
                        Icon(Icons.add, size: 18, color: Colors.blueAccent),
                        SizedBox(width: 6),
                        Text('Tạo danh mục mới...', style: TextStyle(color: Colors.blueAccent)),
                      ]),
                    ),
                  ],
                  onChanged: (val) async {
                    if (val == '__new__') {
                      final newName = await _showNewCategoryDialog(ctx);
                      if (newName != null && newName.isNotEmpty) {
                        setDialogState(() => selectedCategoryName = newName);
                      }
                    } else {
                      setDialogState(() => selectedCategoryName = val);
                    }
                  },
                  hint: const Text('Chọn danh mục'),
                ),
                const SizedBox(height: 16),
              ] else ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).brightness == Brightness.dark ? Colors.grey.shade800 : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.label_outline, color: Colors.blueGrey),
                      const SizedBox(width: 10),
                      Text(selectedCategoryName ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Hạn mức chi tiêu (₫)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  prefixIcon: const Icon(Icons.monetization_on_outlined),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            ElevatedButton(
              onPressed: () async {
                final name = selectedCategoryName;
                final amount = double.tryParse(amountCtrl.text.trim());
                if (name == null || name.isEmpty || amount == null || amount <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Vui lòng chọn danh mục và nhập hạn mức hợp lệ!'), backgroundColor: Colors.red),
                  );
                  return;
                }
                Navigator.pop(ctx);
                await _saveBudget(categoryName: name, amount: amount);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.deepPurple,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _showNewCategoryDialog(BuildContext parentCtx) async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: parentCtx,
      builder: (ctx) => AlertDialog(
        title: const Text('Tạo danh mục mới'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Tên danh mục (vd: Ăn uống, Xăng xe...)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Tạo'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveBudget({required String categoryName, required double amount}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final res = await http.post(
        Uri.parse('http://10.0.2.2:3000/api/budgets'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'categoryName': categoryName, 'amount': amount}),
      );
      if (!mounted) return;
      final data = jsonDecode(res.body);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(data['message'] ?? (res.statusCode == 200 ? 'Đã lưu!' : 'Lỗi')),
        backgroundColor: res.statusCode == 200 ? Colors.green : Colors.red,
      ));
      if (res.statusCode == 200) _fetchAll();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lỗi kết nối'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _deleteBudget(int id, String categoryName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa ngân sách'),
        content: Text('Bạn có chắc muốn xóa ngân sách cho danh mục "$categoryName"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final res = await http.delete(
        Uri.parse('http://10.0.2.2:3000/api/budgets/$id'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (!mounted) return;
      final data = jsonDecode(res.body);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(data['message'] ?? 'Đã xóa!'),
        backgroundColor: res.statusCode == 200 ? Colors.green : Colors.red,
      ));
      if (res.statusCode == 200) _fetchAll();
    } catch (_) {}
  }

  Color _progressColor(int percentage, bool isOver) {
    if (isOver) return Colors.red;
    if (percentage >= 80) return Colors.orange;
    return Colors.deepPurple;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ngân sách', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _fetchAll,
            tooltip: 'Tải lại',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Colors.deepPurple))
          : RefreshIndicator(
              onRefresh: _fetchAll,
              color: Colors.deepPurple,
              child: CustomScrollView(
                slivers: [
                  // Summary header
                  SliverToBoxAdapter(
                    child: Container(
                      margin: const EdgeInsets.all(0),
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
                      decoration: const BoxDecoration(
                        color: Colors.deepPurple,
                        borderRadius: BorderRadius.only(
                          bottomLeft: Radius.circular(30),
                          bottomRight: Radius.circular(30),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tháng ${DateTime.now().month}/${DateTime.now().year}',
                            style: const TextStyle(color: Colors.white70, fontSize: 14),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _SummaryChip(
                                label: 'Tổng ngân sách',
                                value: _formatCurrency(_budgets.fold(0.0, (s, b) => s + (b['amount'] as num).toDouble())),
                                color: Colors.purple.shade200,
                              ),
                              _SummaryChip(
                                label: 'Đã chi',
                                value: _formatCurrency(_budgets.fold(0.0, (s, b) => s + (b['spentAmount'] as num).toDouble())),
                                color: Colors.orange.shade200,
                              ),
                              _SummaryChip(
                                label: 'Cảnh báo',
                                value: '${_budgets.where((b) => b['isOver'] == true || b['isNearLimit'] == true).length} danh mục',
                                color: Colors.red.shade200,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Budget list header
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Danh sách ngân sách (${_budgets.length})',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Empty state
                  if (_budgets.isEmpty)
                    SliverToBoxAdapter(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(40),
                          child: Column(
                            children: [
                              Icon(Icons.account_balance_wallet_outlined, size: 72, color: Colors.grey.shade300),
                              const SizedBox(height: 16),
                              Text(
                                'Chưa có ngân sách nào',
                                style: TextStyle(fontSize: 17, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Nhấn nút + để thêm hạn mức\ncho từng danh mục chi tiêu',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey.shade400),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // Budget cards
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (ctx, i) {
                          final b = _budgets[i];
                          final int pct = (b['percentage'] as num).toInt();
                          final bool isOver = b['isOver'] == true;
                          final bool isNear = b['isNearLimit'] == true;
                          final double spent = (b['spentAmount'] as num).toDouble();
                          final double total = (b['amount'] as num).toDouble();
                          final String catName = b['category']?['name'] ?? 'Không rõ';
                          final Color color = _progressColor(pct, isOver);

                          return Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.06),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                              border: isOver
                                  ? Border.all(color: Colors.red.shade300, width: 1.5)
                                  : isNear
                                      ? Border.all(color: Colors.orange.shade300, width: 1.5)
                                      : null,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: color.withOpacity(0.15),
                                        child: Icon(
                                          isOver ? Icons.warning_amber_rounded : Icons.label_outline,
                                          color: color,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(catName,
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                            if (isOver)
                                              Text('⚠️ Đã vượt hạn mức!',
                                                  style: TextStyle(color: Colors.red.shade700, fontSize: 12))
                                            else if (isNear)
                                              Text('🔔 Gần đến hạn mức',
                                                  style: TextStyle(color: Colors.orange.shade700, fontSize: 12)),
                                          ],
                                        ),
                                      ),
                                      PopupMenuButton<String>(
                                        onSelected: (val) {
                                          if (val == 'edit') {
                                            _showSetBudgetDialog(existing: b);
                                          } else if (val == 'delete') {
                                            _deleteBudget(b['id'] as int, catName);
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          const PopupMenuItem(
                                            value: 'edit',
                                            child: Row(children: [
                                              Icon(Icons.edit_outlined, size: 18),
                                              SizedBox(width: 8),
                                              Text('Chỉnh sửa'),
                                            ]),
                                          ),
                                          const PopupMenuItem(
                                            value: 'delete',
                                            child: Row(children: [
                                              Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                              SizedBox(width: 8),
                                              Text('Xóa', style: TextStyle(color: Colors.red)),
                                            ]),
                                          ),
                                        ],
                                        child: const Icon(Icons.more_vert, color: Colors.grey),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Đã chi: ${_formatCurrency(spent)}',
                                        style: TextStyle(
                                          color: isOver ? Colors.red : Colors.grey.shade700,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      Text(
                                        'Hạn mức: ${_formatCurrency(total)}',
                                        style: const TextStyle(fontSize: 13, color: Colors.grey),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: LinearProgressIndicator(
                                      value: isOver ? 1.0 : (pct / 100).clamp(0.0, 1.0),
                                      minHeight: 10,
                                      backgroundColor: Theme.of(context).brightness == Brightness.dark ? Colors.grey.shade800 : Colors.grey.shade200,
                                      valueColor: AlwaysStoppedAnimation<Color>(color),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: Text(
                                      isOver ? 'Vượt ${_formatCurrency(spent - total)}' : '$pct%',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: color,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                        childCount: _budgets.length,
                      ),
                    ),
                  ),
                ],
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showSetBudgetDialog(),
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Thêm ngân sách'),
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _SummaryChip({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: color, fontSize: 11)),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
      ],
    );
  }
}
