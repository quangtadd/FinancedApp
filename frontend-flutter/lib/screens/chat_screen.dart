import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;

  ChatMessage(this.text, this.isUser) : timestamp = DateTime.now();
}

const String _baseUrl = 'http://10.0.2.2:3000/api/chat';

// Gợi ý câu hỏi nhanh
const List<Map<String, String>> _quickSuggestions = [
  {'icon': '💰', 'label': 'Số dư của tôi?'},
  {'icon': '📉', 'label': 'Chi tiêu tháng này?'},
  {'icon': '📊', 'label': 'Xu hướng 6 tháng'},
  {'icon': '💡', 'label': 'Lời khuyên tài chính'},
  {'icon': '📋', 'label': 'Ngân sách 50/30/20'},
  {'icon': '🐷', 'label': 'Lợn đất của tôi?'},
];

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  _ChatScreenState createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with TickerProviderStateMixin {
  final List<ChatMessage> _messages = [];
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _isTyping = false;
  bool _historyLoading = true; // Đang tải lịch sử từ server
  late AnimationController _typingAnimController;
  late Animation<double> _typingAnim;
  bool _showSuggestions = true;

  @override
  void initState() {
    super.initState();
    _typingAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);
    _typingAnim = CurvedAnimation(
      parent: _typingAnimController,
      curve: Curves.easeInOut,
    );

    // Tin nhắn chào mừng ban đầu
    _messages.add(ChatMessage(
      '👋 Xin chào! Tôi là **FinBot** – trợ lý tài chính AI của bạn.\n\nHãy hỏi tôi về số dư, thu chi, lời khuyên tiết kiệm, hoặc chọn một gợi ý bên dưới!',
      false,
    ));

    _loadHistory();
  }

  Future<void> _loadHistory() async {
    try {
      final token = await _getToken();
      final response = await http.get(
        Uri.parse('$_baseUrl/history'),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List<dynamic> history = data['data'] ?? [];

        if (history.isNotEmpty && mounted) {
          setState(() {
            _messages.clear();
            for (var item in history) {
              final isUser = item['role'] == 'user';
              final text = (item['parts'] as List?)?.firstOrNull?['text'] ?? '';
              if (text.isNotEmpty) _messages.add(ChatMessage(text, isUser));
            }
            _showSuggestions = false;
          });
          Future.delayed(const Duration(milliseconds: 100), _scrollToBottom);
        }
      }
    } catch (e) {
      debugPrint('Lỗi tải lịch sử chat: $e');
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  @override
  void dispose() {
    _typingAnimController.dispose();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<String?> _getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<void> _sendMessage({String? quickText}) async {
    // Chặn gửi khi đang load history hoặc đang chờ phản hồi
    if (_isTyping || _historyLoading) return;
    final text = quickText ?? _controller.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _messages.add(ChatMessage(text, true));
      _controller.clear();
      _isTyping = true;
      _showSuggestions = false;
    });
    _scrollToBottom();

    try {
      final token = await _getToken();
      final response = await http.post(
        Uri.parse('$_baseUrl/message'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'message': text}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          _messages.add(ChatMessage(data['data']['reply'], false));
          _isTyping = false;
        });
      } else {
        setState(() {
          _messages.add(ChatMessage('❌ Lỗi kết nối máy chủ (${response.statusCode}).', false));
          _isTyping = false;
        });
      }
    } catch (_) {
      setState(() {
        _messages.add(ChatMessage('❌ Không thể kết nối đến máy chủ. Hãy kiểm tra kết nối mạng.', false));
        _isTyping = false;
      });
    }
    _scrollToBottom();
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa lịch sử chat?'),
        content: const Text('Cuộc trò chuyện sẽ được bắt đầu lại từ đầu. FinBot sẽ không nhớ các câu hỏi trước.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Xóa', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final token = await _getToken();
      await http.delete(
        Uri.parse('$_baseUrl/history'),
        headers: {'Authorization': 'Bearer $token'},
      );
    } catch (_) {}

    setState(() {
      _messages.clear();
      _messages.add(ChatMessage(
        '🔄 Lịch sử đã được xóa! Tôi là **FinBot**, sẵn sàng giúp bạn quản lý tài chính thông minh hơn.',
        false,
      ));
      _showSuggestions = true;
    });
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 150), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Widget _buildMessageBubble(ChatMessage msg) {
    final isUser = msg.isUser;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(
          top: 4,
          bottom: 4,
          left: isUser ? 60 : 0,
          right: isUser ? 0 : 60,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isUser
              ? Colors.blue.shade600
              : (isDark ? Colors.grey.shade800 : Colors.grey.shade100),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isUser ? 18 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 18),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.07),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: isUser
            ? Text(
                msg.text,
                style: const TextStyle(color: Colors.white, fontSize: 15),
              )
            : MarkdownBody(
                data: msg.text,
                styleSheet: MarkdownStyleSheet(
                  p: TextStyle(
                    color: isDark ? Colors.white : Colors.black87,
                    fontSize: 15,
                    height: 1.5,
                  ),
                  strong: TextStyle(
                    color: isDark ? Colors.white : Colors.black,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                  em: TextStyle(
                    color: isDark ? Colors.white70 : Colors.black54,
                    fontStyle: FontStyle.italic,
                    fontSize: 14,
                  ),
                  listBullet: TextStyle(
                    color: isDark ? Colors.white : Colors.black87,
                    fontSize: 15,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildTypingIndicator() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 4, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isDark ? Colors.grey.shade800 : Colors.grey.shade100,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomRight: Radius.circular(18),
            bottomLeft: Radius.circular(4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            return FadeTransition(
              opacity: Tween<double>(begin: 0.2, end: 1.0).animate(
                CurvedAnimation(
                  parent: _typingAnimController,
                  curve: Interval(i * 0.2, 0.6 + i * 0.2, curve: Curves.easeInOut),
                ),
              ),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.blue.shade400,
                  shape: BoxShape.circle,
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildQuickSuggestions() {
    return Container(
      height: 42,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: _quickSuggestions.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final s = _quickSuggestions[i];
          return ActionChip(
            avatar: Text(s['icon']!, style: const TextStyle(fontSize: 16)),
            label: Text(s['label']!, style: const TextStyle(fontSize: 13)),
            onPressed: () => _sendMessage(quickText: s['label']),
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            side: BorderSide.none,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 4),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: Colors.blue.shade600,
              child: const Text('🤖', style: TextStyle(fontSize: 16)),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'FinBot',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Trợ lý tài chính AI',
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurface.withOpacity(0.6),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'Xóa lịch sử chat',
            onPressed: _clearHistory,
          ),
        ],
        elevation: 1,
      ),
      body: Column(
        children: [
          // Danh sách tin nhắn
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              itemCount: _messages.length + (_isTyping ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _messages.length && _isTyping) {
                  return _buildTypingIndicator();
                }
                return _buildMessageBubble(_messages[index]);
              },
            ),
          ),

          // Gợi ý câu hỏi nhanh
          if (_showSuggestions) _buildQuickSuggestions(),

          // Thanh nhập liệu
          Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      enabled: !_historyLoading,
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: _historyLoading
                            ? 'Đang tải lịch sử...'
                            : 'Hỏi FinBot về tài chính của bạn...',
                        hintStyle: TextStyle(color: Colors.grey.shade500),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: theme.colorScheme.surfaceContainerHighest.withOpacity(0.5),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        suffixIcon: _historyLoading
                            ? const Padding(
                                padding: EdgeInsets.all(12),
                                child: SizedBox(
                                  width: 16, height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                              )
                            : ValueListenableBuilder<TextEditingValue>(
                                valueListenable: _controller,
                                builder: (_, value, _) {
                                  if (value.text.isEmpty) return const SizedBox.shrink();
                                  return IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () => _controller.clear(),
                                  );
                                },
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    child: FloatingActionButton.small(
                      heroTag: 'chat_fab_send',
                      onPressed: (_isTyping || _historyLoading) ? null : _sendMessage,
                      backgroundColor: (_isTyping || _historyLoading) ? Colors.grey : Colors.blue.shade600,
                      elevation: 2,
                      child: (_isTyping || _historyLoading)
                          ? const SizedBox(
                              width: 18, height: 18,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : const Icon(Icons.send_rounded, color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
