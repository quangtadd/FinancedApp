import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AddTransactionScreen extends StatefulWidget {
  const AddTransactionScreen({super.key});

  @override
  _AddTransactionScreenState createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  final _budgetController = TextEditingController();

  String _type = 'EXPENSE';
  String _categoryName = 'Ăn uống';
  bool _isLoading = false;
  bool _setBudget = false;

  final List<String> _expenseCategories = [
    'Ăn uống', 'Mua sắm', 'Di chuyển', 'Hóa đơn', 'Giải trí', 'Khác', '+ Thêm mới...',
  ];
  final List<String> _incomeCategories = [
    'Lương', 'Thưởng', 'Lãi tiết kiệm', 'Đầu tư', 'Khác', '+ Thêm mới...',
  ];

  // categoryName -> budgetAmount
  Map<String, double> _existingBudgets = {};

  @override
  void initState() {
    super.initState();
    _loadBudgets();
  }

  Future<void> _loadBudgets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final res = await http.get(
        Uri.parse('http://10.0.2.2:3000/api/budgets'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final buds = data['data'] as List;
        setState(() {
          _existingBudgets = {
            for (var b in buds)
              (b['category']['name'] as String): (b['amount'] as num).toDouble()
          };
          // Nếu danh mục mặc định đã có budget, bật switch và điền giá trị
          if (_existingBudgets.containsKey(_categoryName)) {
            _setBudget = true;
            _budgetController.text = _existingBudgets[_categoryName]!.toStringAsFixed(0);
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _showAddCategoryDialog() async {
    final controller = TextEditingController();
    bool dialogSetBudget = false;
    final dialogBudgetController = TextEditingController();

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              title: const Text('Thêm danh mục mới'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: controller,
                    decoration: const InputDecoration(hintText: 'Nhập tên danh mục... (VD: Tiền vợ cho)'),
                  ),
                  if (_type == 'EXPENSE') ...[
                    const SizedBox(height: 16),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: Colors.orange,
                      title: const Text('Thiết lập hạn mức', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                      subtitle: const Text('Cảnh báo khi chi vượt mức', style: TextStyle(fontSize: 12)),
                      value: dialogSetBudget,
                      onChanged: (val) {
                        setStateDialog(() {
                          dialogSetBudget = val;
                        });
                      },
                    ),
                    if (dialogSetBudget)
                      TextField(
                        controller: dialogBudgetController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Hạn mức tháng này (VNĐ)',
                          prefixIcon: const Icon(Icons.savings, color: Colors.orange),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                  ],
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
                ElevatedButton(
                  onPressed: () {
                    final name = controller.text.trim();
                    if (name.isEmpty) return;
                    Navigator.pop(context, {
                      'name': name,
                      'setBudget': dialogSetBudget,
                      'budgetAmount': dialogBudgetController.text.trim(),
                    });
                  },
                  child: const Text('Thêm'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null) {
      final name = result['name'] as String;
      setState(() {
        if (_type == 'EXPENSE') {
          if (!_expenseCategories.contains(name)) _expenseCategories.insert(_expenseCategories.length - 1, name);
        } else {
          if (!_incomeCategories.contains(name)) _incomeCategories.insert(_incomeCategories.length - 1, name);
        }
        _categoryName = name;
        
        final hasBudget = _existingBudgets.containsKey(name) && _type == 'EXPENSE';
        if (hasBudget) {
          _setBudget = true;
          _budgetController.text = _existingBudgets[name]!.toStringAsFixed(0);
        } else {
          _setBudget = result['setBudget'] as bool;
          _budgetController.text = result['budgetAmount'] as String;
        }
      });
    } else {
      if (_categoryName == '+ Thêm mới...') {
        setState(() => _categoryName = _type == 'EXPENSE' ? _expenseCategories.first : _incomeCategories.first);
      }
    }
  }

  Future<void> _submitTransaction() async {
    final amountText = _amountController.text.replaceAll(',', '');
    if (amountText.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Vui lòng nhập số tiền')));
      return;
    }
    final amountParsed = double.tryParse(amountText) ?? 0;
    if (amountParsed < 500) {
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
    if (_categoryName == '+ Thêm mới...' || _categoryName.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bạn chưa nhập tên danh mục, không thể lưu!', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    // Validate budget nếu bật và là danh mục chưa có budget
    final hasExistingBudget = _existingBudgets.containsKey(_categoryName);
    if (_setBudget && _type == 'EXPENSE' && !hasExistingBudget) {
      final budgetText = _budgetController.text.trim();
      if (budgetText.isEmpty || double.tryParse(budgetText) == null || double.parse(budgetText) <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Vui lòng nhập hạn mức hợp lệ!'), backgroundColor: Colors.orange),
        );
        return;
      }
    }

    setState(() => _isLoading = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      const baseUrl = 'http://10.0.2.2:3000/api';

      // Chỉ lưu budget nếu bật VÀ là danh mục chưa có budget (tránh ghi đè)
      if (_setBudget && _type == 'EXPENSE' && !hasExistingBudget) {
        await http.post(
          Uri.parse('$baseUrl/budgets'),
          headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
          body: jsonEncode({'categoryName': _categoryName, 'amount': double.parse(_budgetController.text.trim())}),
        );
      }

      // Tạo giao dịch
      final response = await http.post(
        Uri.parse('$baseUrl/transactions'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'amount': double.parse(amountText),
          'type': _type,
          'categoryName': _categoryName,
          'note': _noteController.text,
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200 && data['status'] == 'success') {
        if (!mounted) return;
        final budgetAlert = data['budgetAlert'];
        if (budgetAlert != null && budgetAlert['type'] != null) {
          Navigator.pop(context, true);
          _showBudgetAlert(budgetAlert['type'], budgetAlert['message']);
        } else {
          Navigator.pop(context, true);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Thêm giao dịch thành công! 🎉'), backgroundColor: Colors.green),
          );
        }
      } else {
        throw Exception(data['message'] ?? 'Lỗi không xác định');
      }
    } catch (e) {
      final errorMsg = e.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMsg), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showBudgetAlert(String type, String message) {
    final isOver = type == 'OVER';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(isOver ? Icons.warning_rounded : Icons.notifications_active, color: isOver ? Colors.red : Colors.orange, size: 28),
            const SizedBox(width: 10),
            Text(isOver ? 'Vượt hạn mức!' : 'Gần hạn mức!', style: TextStyle(color: isOver ? Colors.red : Colors.orange)),
          ],
        ),
        content: Text(message),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(backgroundColor: isOver ? Colors.red : Colors.orange, foregroundColor: Colors.white),
            child: const Text('Đã hiểu'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<String> currentCategories = _type == 'EXPENSE' ? _expenseCategories : _incomeCategories;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Thêm Giao Dịch', style: TextStyle(fontWeight: FontWeight.bold)),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Switcher Thu / Chi
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _type = 'EXPENSE';
                        _categoryName = _expenseCategories.first;
                        final hasBudget = _existingBudgets.containsKey(_categoryName);
                        _setBudget = hasBudget;
                        _budgetController.text = hasBudget ? _existingBudgets[_categoryName]!.toStringAsFixed(0) : '';
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark 
                            ? (_type == 'EXPENSE' ? Colors.red.shade900.withOpacity(0.3) : Colors.grey.shade800)
                            : (_type == 'EXPENSE' ? Colors.red.shade50 : Colors.grey.shade100),
                        border: Border.all(color: _type == 'EXPENSE' ? Colors.red : Colors.transparent),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text('Chi tiêu', style: TextStyle(color: _type == 'EXPENSE' ? Colors.red : Theme.of(context).textTheme.bodyLarge?.color, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _type = 'INCOME';
                        _categoryName = _incomeCategories.first;
                        _setBudget = false;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? (_type == 'INCOME' ? Colors.green.shade900.withOpacity(0.3) : Colors.grey.shade800)
                            : (_type == 'INCOME' ? Colors.green.shade50 : Colors.grey.shade100),
                        border: Border.all(color: _type == 'INCOME' ? Colors.green : Colors.transparent),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text('Thu nhập', style: TextStyle(color: _type == 'INCOME' ? Colors.green : Theme.of(context).textTheme.bodyLarge?.color, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 30),

            // Nhập số tiền
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: _type == 'EXPENSE' ? Colors.red : Colors.green),
              decoration: InputDecoration(
                labelText: 'Số lượng (VNĐ)',
                labelStyle: const TextStyle(fontSize: 16, color: Colors.grey),
                prefixIcon: const Icon(Icons.attach_money, size: 30),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(15)),
              ),
            ),
            const SizedBox(height: 20),

            // Dropdown danh mục
            DropdownButtonFormField<String>(
              initialValue: currentCategories.contains(_categoryName) ? _categoryName : currentCategories.first,
              items: currentCategories.map((c) {
                final hasBudget = _existingBudgets.containsKey(c);
                return DropdownMenuItem(
                  value: c,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        c,
                        style: TextStyle(
                          color: c == '+ Thêm mới...' ? Colors.blue : Theme.of(context).textTheme.bodyLarge?.color,
                          fontWeight: c == '+ Thêm mới...' ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      if (hasBudget && c != '+ Thêm mới...') ...[
                        const SizedBox(width: 8),
                        Icon(Icons.savings, size: 16, color: Colors.orange.shade600),
                      ],
                    ],
                  ),
                );
              }).toList(),
              onChanged: (val) {
                if (val == '+ Thêm mới...') {
                  _showAddCategoryDialog();
                } else if (val != null) {
                  setState(() {
                    _categoryName = val;
                    final hasBudget = _existingBudgets.containsKey(val) && _type == 'EXPENSE';
                    if (hasBudget) {
                      _setBudget = true;
                      _budgetController.text = _existingBudgets[val]!.toStringAsFixed(0);
                    } else {
                      _setBudget = false;
                      _budgetController.clear();
                    }
                  });
                }
              },
              decoration: InputDecoration(
                labelText: 'Danh mục',
                prefixIcon: const Icon(Icons.category),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(15)),
              ),
            ),
            const SizedBox(height: 16),

            // Ghi chú
            TextField(
              controller: _noteController,
              decoration: InputDecoration(
                labelText: 'Ghi chú thêm (Tùy chọn)',
                prefixIcon: const Icon(Icons.notes),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(15)),
              ),
            ),
            const SizedBox(height: 30),

            // Nút lưu
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _submitTransaction,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blueAccent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                ),
                child: _isLoading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('LƯU GIAO DỊCH', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}
