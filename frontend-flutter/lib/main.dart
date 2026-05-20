import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/login_screen.dart';
import 'screens/dashboard_screen.dart';
import 'services/notification_service.dart';

void main() async {
  // Báo cho Flutter biết đây là hàm main có Async
  WidgetsFlutterBinding.ensureInitialized();
  
  // Khởi tạo NotificationService
  await NotificationService.instance.init();
  
  // Đọc ổ cứng điện thoại xem có lưu Token trước đó hay chưa?
  final prefs = await SharedPreferences.getInstance();
  final hasToken = prefs.getString('token') != null;
  final isDarkMode = prefs.getBool('isDarkMode') ?? false;

  runApp(FinanceApp(key: FinanceApp.appKey, hasToken: hasToken, isDarkMode: isDarkMode));
}

class FinanceApp extends StatefulWidget {
  final bool hasToken;
  final bool isDarkMode;
  const FinanceApp({super.key, required this.hasToken, required this.isDarkMode});

  // Global key để các screen con có thể gọi toggleTheme
  static final GlobalKey<FinanceAppState> appKey = GlobalKey<FinanceAppState>();

  @override
  State<FinanceApp> createState() => FinanceAppState();
}

class FinanceAppState extends State<FinanceApp> {
  late bool _isDarkMode;

  @override
  void initState() {
    super.initState();
    _isDarkMode = widget.isDarkMode;
  }

  bool get isDarkMode => _isDarkMode;

  void toggleTheme() async {
    setState(() {
      _isDarkMode = !_isDarkMode;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isDarkMode', _isDarkMode);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quản lý tài chính',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        fontFamily: 'Inter',
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.grey.shade100,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      darkTheme: ThemeData(
        primarySwatch: Colors.blue,
        fontFamily: 'Inter',
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF121212),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1E1E1E),
          foregroundColor: Colors.white,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: const Color(0xFF1E1E1E),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        colorScheme: const ColorScheme.dark(
          primary: Colors.blueAccent,
          surface: Color(0xFF1E1E1E),
        ),
      ),
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      debugShowCheckedModeBanner: false,
      // Tính năng điều hướng thông minh (Smart routing)
      home: widget.hasToken ? const DashboardScreen() : LoginScreen(),
    );
  }
}
