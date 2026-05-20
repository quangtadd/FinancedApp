import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

const String _baseUrl = 'http://10.0.2.2:3000/api';

class AddBillScreen extends StatefulWidget {
  const AddBillScreen({super.key});

  @override
  State<AddBillScreen> createState() => _AddBillScreenState();
}

class _AddBillScreenState extends State<AddBillScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _totalAmountController = TextEditingController();
  final _descController = TextEditingController();

  String _splitMethod = 'EQUAL'; // EQUAL | EXACT | PERCENTAGE
  bool _isLoading = false;

  // Danh sách người tham gia
  // { 'displayName': '', 'email': '', 'amount': 0.0, 'percentage': 0.0, 'isCreator': false }
  final List<Map<String, dynamic>> _participants = [];

  // Controllers cho từng participant
  final List<TextEditingController> _emailCtrlList = [];
  final List<TextEditingController> _nameCtrlList = [];
  final List<TextEditingController> _amountCtrlList = [];
  final List<TextEditingController> _pctCtrlList = [];

  final _currencyFormat = NumberFormat('#,###', 'vi_VN');

  @override
  void initState() {
    super.initState();
    _addParticipantRow(); // Ít nhất 1 người tham gia (không phải creator)
  }

  @override
  void dispose() {
    _nameController.dispose();
    _totalAmountController.dispose();
    _descController.dispose();
    for (final c in _emailCtrlList) {
      c.dispose();
    }
    for (final c in _nameCtrlList) {
      c.dispose();
    }
    for (final c in _amountCtrlList) {
      c.dispose();
    }
    for (final c in _pctCtrlList) {
      c.dispose();
    }
    super.dispose();
  }

  void _addParticipantRow() {
    setState(() {
      _participants.add({
        'displayName': '',
        'email': '',
        'amount': 0.0,
        'percentage': 0.0,
        'isCreator': false,
      });
      _emailCtrlList.add(TextEditingController());
      _nameCtrlList.add(TextEditingController());
      _amountCtrlList.add(TextEditingController());
      _pctCtrlList.add(TextEditingController());
    });
  }

  void _removeParticipantRow(int index) {
    if (_participants.length <= 1) return;
    setState(() {
      _participants.removeAt(index);
      _emailCtrlList.removeAt(index).dispose();
      _nameCtrlList.removeAt(index).dispose();
      _amountCtrlList.removeAt(index).dispose();
      _pctCtrlList.removeAt(index).dispose();
    });
  }

  double get _totalAmount =>
      double.tryParse(
        _totalAmountController.text.replaceAll('.', '').replaceAll(',', '.'),
      ) ??
      0;

  // Tính số tiền chia đều
  double get _equalShare {
    final total = _totalAmount;
    if (total <= 0 || _participants.isEmpty) return 0;
    return total / (_participants.length + 1); // +1 cho creator
  }

  String _formatAmount(double amt) {
    if (amt <= 0) return '0 ₫';
    return '${_currencyFormat.format(amt.round())} ₫';
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_participants.isEmpty) {
      _showError('Cần ít nhất 1 người tham gia khác!');
      return;
    }

    final total = _totalAmount;
    if (total <= 0) {
      _showError('Tổng tiền phải lớn hơn 0!');
      return;
    }

    // Build participants list
    final List<Map<String, dynamic>> participantPayload = [];

    // Thêm creator vào đầu (isCreator: true)
    participantPayload.add({
      'isCreator': true,
      'amount': _splitMethod == 'EQUAL' ? _equalShare : 0.0,
      'percentage': _splitMethod == 'PERCENTAGE'
          ? 100.0 / (_participants.length + 1)
          : 0.0,
    });

    for (int i = 0; i < _participants.length; i++) {
      final email = _emailCtrlList[i].text.trim();
      final displayName = _nameCtrlList[i].text.trim();

      if (email.isEmpty) {
        _showError('Vui lòng nhập email cho người tham gia ${i + 1}!');
        return;
      }

      final Map<String, dynamic> p = {
        'email': email,
        'displayName': displayName.isNotEmpty ? displayName : email,
        'isCreator': false,
      };

      if (_splitMethod == 'EQUAL') {
        p['amount'] = _equalShare;
      } else if (_splitMethod == 'EXACT') {
        final amt = double.tryParse(_amountCtrlList[i].text) ?? 0;
        if (amt <= 0) {
          _showError('Nhập số tiền cho người tham gia ${i + 1}!');
          return;
        }
        p['amount'] = amt;
      } else {
        final pct = double.tryParse(_pctCtrlList[i].text) ?? 0;
        if (pct <= 0) {
          _showError('Nhập % cho người tham gia ${i + 1}!');
          return;
        }
        p['percentage'] = pct;
      }

      participantPayload.add(p);
    }

    // Validate EXACT sum
    if (_splitMethod == 'EXACT') {
      double sum = participantPayload.fold(
        0.0,
        (acc, p) => acc + (p['amount'] as double),
      );
      if ((sum - total).abs() > 1) {
        _showError(
          'Tổng số tiền phân bổ (${_formatAmount(sum)}) không khớp với hóa đơn (${_formatAmount(total)})!',
        );
        return;
      }
    }

    // Validate PERCENTAGE sum
    if (_splitMethod == 'PERCENTAGE') {
      double sumPct = participantPayload.fold(
        0.0,
        (acc, p) => acc + ((p['percentage'] ?? 0) as double),
      );
      if ((sumPct - 100).abs() > 0.5) {
        _showError(
          'Tổng tỷ lệ % phải bằng 100% (hiện tại: ${sumPct.toStringAsFixed(1)}%)!',
        );
        return;
      }
    }

    setState(() => _isLoading = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');

      final response = await http.post(
        Uri.parse('$_baseUrl/bills'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'name': _nameController.text.trim(),
          'description': _descController.text.trim(),
          'totalAmount': total,
          'splitMethod': _splitMethod,
          'participants': participantPayload,
        }),
      );

      final data = jsonDecode(response.body);
      if (!mounted) return;

      if (response.statusCode == 201 && data['status'] == 'success') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(data['message'] ?? 'Đã tạo hóa đơn thành công!'),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context, true); // true = reload danh sách
      } else {
        _showError(data['message'] ?? 'Lỗi tạo hóa đơn!');
      }
    } catch (e) {
      _showError('Lỗi kết nối: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Colors.deepPurple;

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF121212)
          : const Color(0xFFF5F5FA),
      appBar: AppBar(
        title: const Text(
          'Tạo hóa đơn chia tiền',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Thông tin hóa đơn ──
              _buildSectionCard(
                isDark: isDark,
                title: '📋 Thông tin hóa đơn',
                color: primaryColor,
                children: [
                  _buildTextField(
                    controller: _nameController,
                    label: 'Tên hóa đơn',
                    hint: 'VD: Ăn lẩu sinh nhật, Đi Đà Lạt...',
                    icon: Icons.receipt_long,
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Nhập tên hóa đơn!'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  _buildTextField(
                    controller: _totalAmountController,
                    label: 'Tổng số tiền (₫)',
                    hint: 'VD: 500000',
                    icon: Icons.attach_money,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    validator: (v) {
                      if (v == null || v.isEmpty) return 'Nhập tổng tiền!';
                      if ((double.tryParse(v) ?? 0) <= 0)
                        return 'Số tiền phải > 0!';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildTextField(
                    controller: _descController,
                    label: 'Ghi chú (tùy chọn)',
                    hint: 'VD: Thân hữu A, B, C...',
                    icon: Icons.notes,
                    maxLines: 2,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // ── Phương thức chia ──
              _buildSectionCard(
                isDark: isDark,
                title: '⚖️ Cách chia tiền',
                color: Colors.orange,
                children: [
                  _buildSplitMethodSelector(isDark),
                  if (_splitMethod == 'EQUAL' && _totalAmount > 0) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.green.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.green.shade300),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.calculate, color: Colors.green),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Mỗi người trả: ${_formatAmount(_equalShare)}\n(${_participants.length + 1} người, bao gồm bạn)',
                              style: TextStyle(
                                color: Colors.green.shade700,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),

              // ── Danh sách người tham gia ──
              _buildSectionCard(
                isDark: isDark,
                title: '👥 Người tham gia',
                color: Colors.blue,
                children: [
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _participants.length,
                    separatorBuilder: (_, _) => const Divider(height: 24),
                    itemBuilder: (_, i) => _buildParticipantRow(i, isDark),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _addParticipantRow,
                      icon: const Icon(Icons.person_add),
                      label: const Text('Thêm người'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.blue,
                        side: const BorderSide(color: Colors.blue),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // ── Nút tạo ──
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 4,
                  ),
                  child: _isLoading
                      ? const CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        )
                      : const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.send_rounded),
                            SizedBox(width: 10),
                            Text(
                              'Tạo & Gửi yêu cầu',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildParticipantRow(int i, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: Colors.blue.shade100,
              child: Text(
                '${i + 1}',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.blue.shade800,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Người tham gia ${i + 1}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            if (_participants.length > 1)
              IconButton(
                onPressed: () => _removeParticipantRow(i),
                icon: const Icon(
                  Icons.remove_circle_outline,
                  color: Colors.red,
                  size: 22,
                ),
                tooltip: 'Xóa',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _buildTextField(
          controller: _emailCtrlList[i],
          label: 'Email *',
          hint: 'user@email.com',
          icon: Icons.email_outlined,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 8),
        _buildTextField(
          controller: _nameCtrlList[i],
          label: 'Tên (tùy chọn)',
          hint: 'Tên hiển thị',
          icon: Icons.person_outline,
        ),
        if (_splitMethod == 'EXACT') ...[
          const SizedBox(height: 8),
          _buildTextField(
            controller: _amountCtrlList[i],
            label: 'Số tiền (₫) *',
            hint: 'Nhập số tiền phần của người này',
            icon: Icons.monetization_on_outlined,
            keyboardType: TextInputType.number,
          ),
        ],
        if (_splitMethod == 'PERCENTAGE') ...[
          const SizedBox(height: 8),
          _buildTextField(
            controller: _pctCtrlList[i],
            label: 'Tỷ lệ % *',
            hint: 'VD: 33.3',
            icon: Icons.percent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
        ],
        if (_splitMethod == 'EQUAL' && _totalAmount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '→ Cần trả: ${_formatAmount(_equalShare)}',
              style: TextStyle(
                color: Colors.green.shade600,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSplitMethodSelector(bool isDark) {
    final methods = [
      {
        'value': 'EQUAL',
        'label': 'Chia đều',
        'icon': Icons.balance,
        'color': Colors.green,
      },
      {
        'value': 'EXACT',
        'label': 'Số cụ thể',
        'icon': Icons.edit,
        'color': Colors.blue,
      },
      {
        'value': 'PERCENTAGE',
        'label': 'Tỷ lệ %',
        'icon': Icons.percent,
        'color': Colors.orange,
      },
    ];

    return Row(
      children: methods.map((m) {
        final isSelected = _splitMethod == m['value'];
        final color = m['color'] as Color;
        return Expanded(
          child: GestureDetector(
            onTap: () => setState(() => _splitMethod = m['value'] as String),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              decoration: BoxDecoration(
                color: isSelected
                    ? color.withOpacity(0.15)
                    : (isDark ? Colors.grey.shade800 : Colors.grey.shade100),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected ? color : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    m['icon'] as IconData,
                    color: isSelected ? color : Colors.grey,
                    size: 22,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    m['label'] as String,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: isSelected ? color : Colors.grey,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildSectionCard({
    required bool isDark,
    required String title,
    required Color color,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              border: Border(bottom: BorderSide(color: color.withOpacity(0.2))),
            ),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 18,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    TextInputType? keyboardType,
    int maxLines = 1,
    String? Function(String?)? validator,
    void Function(String)? onChanged,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      validator: validator,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 20),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
      ),
    );
  }
}
