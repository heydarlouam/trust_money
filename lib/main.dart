import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:swm_chart/swm_chart.dart';
import 'package:trust_money/app_toast.dart';
import 'package:trust_money/instrument_utils.dart';
import 'package:trust_money/biquote_stream.dart';
import 'package:trust_money/order_model.dart';
import 'package:trust_money/admin_tickets_screen.dart';
import 'package:trust_money/profile_models.dart';
import 'package:trust_money/profile_widgets.dart';
import 'package:trust_money/deposit_screen.dart';
import 'package:trust_money/withdraw_screen.dart';
import 'package:trust_money/transactions_screen.dart';
import 'package:trust_money/ticket_chat_screen.dart';
import 'package:trust_money/tickets_screen.dart';
import 'package:trust_money/unread_controller.dart';
import 'package:trust_money/text_formatters.dart';
import 'package:uuid/uuid.dart';

// ============================================================
// ۱. مقداردهی اولیه Supabase
// ============================================================
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: 'https://qbnwvshmbulwznxifmpe.supabase.co',
    publishableKey: 'sb_publishable_77kaIpI7ern3_Nir1u8k1g_M7T6kmUo',
  );
  runApp(const MyApp());
}

final supabase = Supabase.instance.client;

/// Maps known Supabase RPC errors to user-friendly messages.
String orderErrorMessage(Object e, {String fallback = 'Error'}) {
  final s = e.toString();
  if (s.contains('Not authenticated')) return 'Please sign in to trade';
  if (s.contains('Account is liquidated')) {
    return 'Account is liquidated. Trading is disabled.';
  }
  if (s.contains('Insufficient margin')) {
    return 'Insufficient margin. Reduce your position size.';
  }
  if (s.contains('Insufficient commission')) {
    return 'Insufficient balance for commission.';
  }
  if (s.contains('No market price')) {
    return 'Market price not available. Please try again.';
  }
  if (s.contains('Invalid pending price')) return 'Enter a valid price';
  if (s.contains('Instrument not found')) return 'Unknown symbol.';
  if (s.contains('Profile not found')) {
    return 'Profile not found. Please contact support.';
  }
  return '$fallback: $e';
}

// ============================================================
// ۵. اپ اصلی و HomeScreen
// ============================================================
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Trust Money',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.red,
          brightness: Brightness.dark,
          primary: Colors.red.shade700,
          onPrimary: Colors.white,
          surface: kCardColor,
          onSurface: kTextColor,
          surfaceContainerLowest: kBgColor,
          surfaceContainerLow: kCardColor,
          surfaceContainer: kCardColor,
          surfaceContainerHigh: kCardColor,
          surfaceContainerHighest: kBorderColor,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: kBgColor,
        canvasColor: kBgColor,
        appBarTheme: const AppBarTheme(
          backgroundColor: kBgColor,
          foregroundColor: Colors.white,
          elevation: 0,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.red.shade700,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0x33FFFFFF)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: kCardColor,
          selectedColor: Colors.red.shade700,
          side: const BorderSide(color: kBorderColor),
          labelStyle: const TextStyle(color: kTextColor),
          secondaryLabelStyle: const TextStyle(color: Colors.white),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: kCardColor,
          indicatorColor: Colors.red.withValues(alpha: 0.14),
          iconTheme: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return IconThemeData(
              color: selected ? Colors.red.shade400 : kGreyText,
            );
          }),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return TextStyle(
              color: selected ? Colors.red.shade400 : kGreyText,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            );
          }),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: kCardColor,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: kBorderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: kBorderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.red, width: 2),
          ),
          prefixIconColor: Colors.red.shade700,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  bool _loggedIn = false;
  StreamSubscription<AuthState>? _authSub;
  final UnreadController _unread = UnreadController.instance;

  @override
  void initState() {
    super.initState();
    _loggedIn = supabase.auth.currentSession != null;
    if (_loggedIn) _initUnread();
    _authSub = supabase.auth.onAuthStateChange.listen((auth) {
      final loggedIn = auth.session != null;
      if (loggedIn == _loggedIn) return;
      setState(() {
        _loggedIn = loggedIn;
        // پس از خروج، اگر کاربر در بخش محدود بود، به پروفایل (ورود) برمی‌گردد
        if (!loggedIn && _tab >= 3) _tab = 5;
      });
      if (loggedIn) {
        _initUnread();
      } else {
        _unread.onIncomingMessage = null;
      }
    });
  }

  Future<void> _initUnread() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    var admin = false;
    try {
      final data = await supabase
          .from('profiles')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      admin = (data?['role'] as String?) == 'admin';
    } catch (_) {
      // Non-fatal; counts/notifications initialize as a regular user.
    }
    if (!mounted) return;
    _unread.onIncomingMessage = (msg) => _showIncomingNotification(msg, admin);
    await _unread.initialize(admin: admin);
  }

  void _showIncomingNotification(TicketMessageModel msg, bool admin) {
    if (!mounted) return;
    const maxLen = 70;
    final snippet = msg.message.length > maxLen
        ? '${msg.message.substring(0, maxLen)}…'
        : msg.message;
    final shortId = msg.ticketId.length > 8
        ? msg.ticketId.substring(0, 8)
        : msg.ticketId;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('New message — ticket #$shortId\n$snippet'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: 'Open',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TicketChatScreen(
                  ticketId: msg.ticketId,
                  viewerRole: admin ? 'admin' : 'user',
                ),
              ),
            ),
          ),
        ),
      );
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: const [
          TradingScreen(),
          ProScreen(),
          WatchlistScreen(),
          PositionsScreen(),
          HistoryScreen(),
          AuthGate(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          // بدون ورود، هر بخش محدود به پروفایل (صفحه ورود/ثبت‌نام) هدایت
          // می‌شود؛ تب‌ها غیرفعال نیستند و دیده می‌شوند.
          if (!_loggedIn && i >= 3) {
            if (i != 5) {
              showTopToast(
                context,
                'Please sign in to access this section',
                info: true,
              );
            }
            setState(() => _tab = 5);
            return;
          }
          setState(() => _tab = i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.candlestick_chart),
            label: 'Trading',
          ),
          NavigationDestination(
            icon: Icon(Icons.dashboard_customize),
            label: 'Pro',
          ),
          NavigationDestination(
            icon: Icon(Icons.donut_large),
            label: 'Watchlist',
          ),
          NavigationDestination(
            icon: Icon(Icons.assessment_outlined),
            label: 'Positions',
          ),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

// ۶. AuthGate و صفحات لاگین/پروفایل
// ============================================================
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = snapshot.data?.session ?? supabase.auth.currentSession;
        if (session == null) return const AuthPage();
        return const ProfilePage();
      },
    );
  }
}

// ============================================================
// ۷. AuthPage (ورود / ثبت‌نام)
// ============================================================
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isLogin = true;
  bool _loading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _fullNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final fullName = _fullNameController.text.trim();

    try {
      final allowed = await supabase.rpc(
        'check_and_increment_rate_limit',
        params: {
          'p_identifier': email,
          'p_type': 'email',
          'p_max_attempts': 3,
          'p_window_minutes': 15,
        },
      );
      if (allowed != true) {
        setState(() {
          _errorMessage = 'Too many attempts. Please try again later.';
          _loading = false;
        });
        return;
      }
    } catch (e) {
      debugPrint('Rate limit RPC error: $e');
    }

    try {
      if (_isLogin) {
        await supabase.auth.signInWithPassword(
          email: email,
          password: password,
        );
      } else {
        await supabase.auth.signUp(
          email: email,
          password: password,
          data: {'full_name': fullName},
        );
      }
    } on AuthException catch (e) {
      setState(() => _errorMessage = _mapAuthError(e));
    } catch (e) {
      setState(() => _errorMessage = 'An unexpected error occurred.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _mapAuthError(AuthException e) {
    final code = e.code?.toLowerCase() ?? '';
    final message = e.message.toLowerCase();
    if (e.statusCode == '429' ||
        message.contains('too many') ||
        message.contains('rate limit')) {
      return 'Too many attempts. Please try again later.';
    }
    if (code == 'user_already_exists' || message.contains('already registered'))
      return 'An account with this email already exists.';
    if (code == 'weak_password' || message.contains('password'))
      return 'Password is too weak.';
    if (code == 'email_address_invalid' || message.contains('email address'))
      return 'The email address is invalid.';
    if (code == 'invalid_credentials' || message.contains('invalid login'))
      return 'Invalid email or password.';
    if (code == 'email_not_confirmed' || message.contains('not confirmed'))
      return 'Please confirm your email address.';
    return e.message;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.account_balance_wallet,
                    size: 64,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _isLogin ? 'Welcome Back' : 'Create Account',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Colors.red.shade700,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (!_isLogin) ...[
                    TextFormField(
                      controller: _fullNameController,
                      decoration: const InputDecoration(
                        labelText: 'Full Name',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Please enter your full name'
                          : null,
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty)
                        return 'Please enter your email';
                      if (!RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(v.trim()))
                        return 'Please enter a valid email address';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    validator: (v) {
                      if (v == null || v.isEmpty)
                        return 'Please enter your password';
                      if (v.length < 6)
                        return 'Password must be at least 6 characters';
                      return null;
                    },
                  ),
                  const SizedBox(height: 24),
                  if (_errorMessage != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline, color: Colors.red.shade700),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(color: Colors.red.shade900),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  FilledButton(
                    onPressed: _loading ? null : _submit,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(_isLogin ? 'Sign In' : 'Sign Up'),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _loading
                        ? null
                        : () {
                            setState(() {
                              _isLogin = !_isLogin;
                              _errorMessage = null;
                              _formKey.currentState?.reset();
                              _passwordController.clear();
                            });
                          },
                    child: Text(
                      _isLogin
                          ? "Don't have an account? Sign Up"
                          : 'Already have an account? Sign In',
                      style: TextStyle(color: Colors.red.shade700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// ۱۱. ProScreen
// ============================================================
class ProScreen extends StatefulWidget {
  const ProScreen({super.key});
  @override
  State<ProScreen> createState() => ProScreenState();
}

class ProScreenState extends State<ProScreen> {
  static const _intervals = [
    '1m',
    '5m',
    '15m',
    '30m',
    '1h',
    '4h',
    '1D',
    '1W',
    '1M',
  ];
  late final ProChartController pro = ProChartController(
    symbol: selection.asset.symbol,
    interval: '1h',
    showVolume: false,
  );
  final BiquoteStreamService _stream = BiquoteStreamService();
  StreamSubscription<Map<String, dynamic>>? _tickSub;
  String? _subscribedSymbol;
  String _interval = '1h';
  bool _loading = true;
  bool _isDarkTheme = true;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    _applyPriceFormat();
    _applyProTheme();
    selection.addListener(_onAssetChanged);
    _connectStream();
    _load(_interval);
  }

  void _applyPriceFormat() {
    final s = pro.mainSeries;
    if (s is CandlestickSeriesApi) {
      s.applyOptions(
        s.options.copyWith(priceFormat: priceFormatFor(selection.asset.symbol)),
      );
    }
  }

  void _onAssetChanged() {
    final newSymbol = selection.asset.symbol;
    final oldSymbol = _subscribedSymbol;
    if (oldSymbol != null && oldSymbol != newSymbol) {
      _stream.unsubscribe([oldSymbol]);
    }
    _subscribedSymbol = newSymbol;
    _stream.subscribe([newSymbol]);
    pro.symbol = newSymbol;
    pro.drawings.select(null);
    pro.drawings.layer.drawings = [];
    pro.trading.clear();
    _applyPriceFormat();
    _load(_interval);
  }

  Future<void> _load(String interval) async {
    final myId = ++_loadId;
    _interval = interval;
    setState(() => _loading = true);
    final data = await BiquoteService.fetchCandles(
      symbol: selection.asset.symbol,
      interval: interval,
      limit: 500,
    );
    if (!mounted || myId != _loadId) return;
    pro.setData(data.bars, volumes: data.hasVolume ? data.volumes : null);
    final n = data.bars.length;
    if (n > 0) {
      pro.chart.timeScale().setVisibleLogicalRange(
        LogicalRange(math.max(0, n - 120).toDouble(), n + 5.0),
      );
      _decorate(data);
    }
    setState(() => _loading = false);
  }

  void _decorate(MarketData data) {
    // هیچ اندیکاتور یا drawing پیش‌فرضی اضافه نمی‌شود.
    // چارت خالی از اندیکاتور و drawing شروع می‌شود.
  }

  Future<void> _connectStream() async {
    try {
      _tickSub?.cancel();
      _tickSub = _stream.tickStream.listen(_onStreamTick);
      await _stream.connect();
      final sym = selection.asset.symbol;
      _subscribedSymbol = sym;
      await _stream.subscribe([sym]);
    } catch (e) {
      debugPrint('Pro stream failed: $e');
    }
  }

  void _onStreamTick(Map<String, dynamic> tick) {
    final symbol = tick['symbol'] as String?;
    if (symbol == null || symbol != selection.asset.symbol) return;
    final mid = (tick['mid'] as num?)?.toDouble();
    if (mid == null || mid <= 0) return;
    if (_loading || pro.bars.isEmpty) return;
    final bar = mergeTick(pro.bars.last, mid, _interval);
    if (bar != null) pro.update(bar);
  }

  void _snack(String text) => showTopToast(context, text);

  /// تغییر تم ProScreen بین Dark و Light
  void _toggleTheme() {
    setState(() {
      _isDarkTheme = !_isDarkTheme;
    });
    _applyProTheme();
  }

  /// اعمال تم روی چارت ProScreen
  void _applyProTheme() {
    final dark = _isDarkTheme;
    final bg = dark ? const Color(0xFF131722) : Colors.white;
    final text = dark ? const Color(0xFFD1D4DC) : const Color(0xFF191919);
    final grid = dark ? const Color(0xFF2A2E39) : const Color(0xFFEFF2F5);
    final border = dark ? const Color(0xFF2A2E39) : const Color(0xFFD6DCDE);

    final chart = pro.chart;
    final o = chart.options;
    chart.applyOptions(
      o.copyWith(
        layout: o.layout.copyWith(backgroundColor: bg, textColor: text),
        grid: GridOptions(
          vertLines: GridLineOptions(color: grid),
          horzLines: GridLineOptions(color: grid),
        ),
        rightPriceScale: o.rightPriceScale.copyWith(borderColor: border),
        timeScale: o.timeScale.copyWith(borderColor: border),
      ),
    );
  }

  @override
  void dispose() {
    selection.removeListener(_onAssetChanged);
    _tickSub?.cancel();
    // _stream.dispose(); → حذف شد: سرویس Singleton است و اتصال
    // WebSocket مشترک نباید با dispose شدن یک صفحه قطع شود.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      SwmProChart(
        controller: pro,
        intervals: _intervals,
        showDrawingToolbar: true,
        onIntervalChanged: _load,
        onSymbolTap: () => _snack('Pick the asset in the Watchlist tab'),
        actions: [
          IconButton(
            tooltip: _isDarkTheme ? 'Light theme' : 'Dark theme',
            icon: Icon(_isDarkTheme ? Icons.light_mode : Icons.dark_mode),
            onPressed: _toggleTheme,
          ),
        ],
      ),
      if (_loading) const Center(child: CircularProgressIndicator()),
    ],
  );
}

// ============================================================
// ۸. ProfilePage (نمایش و ویرایش پروفایل)
// ============================================================
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.red.shade700),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
          ),
        ),
      ],
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _nameController = TextEditingController();
  Map<String, dynamic>? _profile;
  bool _loading = true;
  bool _saving = false;
  bool _editing = false;
  String? _error;
  String? _successMessage;
  final _adminEmailCtrl = TextEditingController();
  final _adminAmountCtrl = TextEditingController();
  List<Map<String, dynamic>> _users = [];
  bool _adminBusy = false;
  String? _adminMessage;
  bool _adminError = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _adminEmailCtrl.dispose();
    _adminAmountCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = supabase.auth.currentUser;
      if (user == null) return;
      final data = await supabase
          .from('profiles')
          .select('id, full_name, balance, role, created_at')
          .eq('id', user.id)
          .single();
      setState(() {
        _profile = data;
        _nameController.text = (data['full_name'] as String?) ?? '';
        _loading = false;
      });
      if ((data['role'] as String?) == 'admin') _loadUsers();
      UnreadController.instance.initialize(
        admin: (data['role'] as String?) == 'admin',
      );
    } catch (e) {
      setState(() {
        _error = 'Failed to load profile.';
        _loading = false;
      });
    }
  }

  Future<void> _saveName() async {
    final newName = _nameController.text.trim();
    if (newName.isEmpty) {
      setState(() => _error = 'Name cannot be empty.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _successMessage = null;
    });
    try {
      final user = supabase.auth.currentUser!;
      await supabase
          .from('profiles')
          .update({'full_name': newName})
          .eq('id', user.id);
      await supabase.auth.updateUser(
        UserAttributes(data: {'full_name': newName}),
      );
      setState(() {
        _profile!['full_name'] = newName;
        _editing = false;
        _successMessage = 'Profile updated successfully.';
      });
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) setState(() => _successMessage = null);
      });
    } catch (e) {
      setState(() => _error = 'Failed to update profile.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign Out'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirmed == true) await supabase.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = supabase.auth.currentUser;

    // ---- Responsive layout helpers (narrow vs wide) ----
    List<Widget> messageBanners() => [
      if (_error != null) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.red.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.red.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Icon(Icons.error_outline, color: Colors.red.shade300),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _error!,
                  style: TextStyle(color: Colors.red.shade200),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => setState(() => _error = null),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
      if (_successMessage != null) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.green.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.green.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green.shade300),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _successMessage!,
                  style: TextStyle(color: Colors.green.shade200),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    ];

    List<Widget> accountCards() => [
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.person_outline, color: Colors.red.shade700),
                  const SizedBox(width: 8),
                  Text('Full Name', style: theme.textTheme.titleMedium),
                  const Spacer(),
                  if (!_editing)
                    IconButton(
                      icon: Icon(
                        Icons.edit_outlined,
                        color: Colors.red.shade700,
                      ),
                      onPressed: () {
                        setState(() {
                          _editing = true;
                          _error = null;
                          _successMessage = null;
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (_editing) ...[
                TextField(
                  controller: _nameController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Enter your full name',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () {
                              setState(() {
                                _editing = false;
                                _error = null;
                                _nameController.text =
                                    (_profile?['full_name'] as String?) ?? '';
                              });
                            },
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _saving ? null : _saveName,
                      child: _saving
                          ? const SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Save'),
                    ),
                  ],
                ),
              ] else
                Text(
                  (_profile?['full_name'] as String?)?.isNotEmpty == true
                      ? _profile!['full_name'] as String
                      : 'Not set',
                  style: theme.textTheme.bodyLarge,
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          leading: Icon(Icons.mail_outline, color: Colors.red.shade700),
          title: Text(
            user?.email ?? '',
            style: theme.textTheme.bodyMedium,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          leading: Icon(
            Icons.account_balance_wallet,
            color: Colors.red.shade700,
          ),
          title: const Text('Balance'),
          trailing: Text(
            _formatBalance(_profile?['balance']),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: Colors.red.shade400,
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          leading: Icon(Icons.badge_outlined, color: Colors.red.shade700),
          title: const Text('Role'),
          trailing: Chip(
            label: Text(
              ((_profile?['role'] as String?) ?? 'user').toUpperCase(),
            ),
            backgroundColor: _roleColor(_profile?['role']),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          leading: Icon(
            Icons.calendar_today_outlined,
            color: Colors.red.shade700,
          ),
          title: const Text('Member Since'),
          trailing: Text(
            _formatDate(_profile?['created_at']),
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ),
    ];

    List<Widget> financeSection() => [
      const _SectionHeader(icon: Icons.savings, title: 'Finance'),
      const SizedBox(height: 10),
      ProfileModuleCard(
        icon: Icons.south_west_rounded,
        title: 'Deposit',
        subtitle: 'Top up your balance with crypto',
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const DepositScreen())),
      ),
      ProfileModuleCard(
        icon: Icons.north_east_rounded,
        title: 'Withdraw',
        subtitle: 'Send funds to an external wallet',
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const WithdrawScreen())),
      ),
      ProfileModuleCard(
        icon: Icons.receipt_long_outlined,
        title: 'Transaction History',
        subtitle: 'Track deposits and withdrawals',
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const TransactionsScreen())),
      ),
    ];

    List<Widget> supportSection() {
      final admin = (_profile?['role'] as String?) == 'admin';
      return [
        const _SectionHeader(icon: Icons.support_agent, title: 'Support'),
        const SizedBox(height: 10),
        ListenableBuilder(
          listenable: UnreadController.instance,
          builder: (context, _) {
            final unread = UnreadController.instance.totalUnread;
            return ProfileModuleCard(
              icon: Icons.chat_bubble_outline,
              title: 'Support Tickets',
              subtitle: admin
                  ? 'Manage user support requests'
                  : 'Contact support and track your requests',
              trailingBadge: unread > 0
                  ? (unread >= 100 ? '99+' : '$unread')
                  : null,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => admin
                      ? const AdminTicketsScreen()
                      : const TicketsScreen(),
                ),
              ),
            );
          },
        ),
      ];
    }

    Widget adminCard() => Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.admin_panel_settings,
                  size: 18,
                  color: Colors.red.shade700,
                ),
                const SizedBox(width: 6),
                const Text(
                  'Admin — Demo Balance',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _adminEmailCtrl,
              decoration: const InputDecoration(
                labelText: 'User email',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _adminAmountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: const [
                      NumericTextFormatter(allowDecimal: true),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'New balance (USD)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _adminBusy ? null : _applyAdminBalance,
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: const Text('Apply'),
                ),
              ],
            ),
            if (_adminMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                _adminMessage!,
                style: TextStyle(
                  fontSize: 12,
                  color: _adminError ? Colors.red : Colors.green,
                ),
              ),
            ],
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Users', style: TextStyle(fontSize: 13)),
              children: [
                for (final u in _users) ...[
                  ListTile(
                    dense: true,
                    title: Text(
                      '${u['full_name'] ?? '(no name)'}',
                      style: const TextStyle(fontSize: 13),
                    ),
                    subtitle: Text(
                      (u['id'] as String).substring(0, 8),
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '\$${_formatBalance(u['balance'])}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: () => _setUserBalance(u),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );

    Widget signOutButton() => SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: _signOut,
        icon: const Icon(Icons.logout),
        label: const Text('Sign Out'),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14),
          foregroundColor: Colors.red.shade400,
          side: BorderSide(color: Colors.red.shade400),
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _loadProfile,
          ),
          IconButton(icon: const Icon(Icons.logout), onPressed: _signOut),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadProfile,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 720;
                  final desktop = constraints.maxWidth >= 1200;
                  return ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 450),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0.08, 0),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: wide
                            ? KeyedSubtree(
                                key: ValueKey(
                                  desktop
                                      ? 'profile-desktop'
                                      : 'profile-tablet',
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ...messageBanners(),
                                    if (desktop) ...[
                                      IntrinsicHeight(
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [...financeSection()],
                                              ),
                                            ),
                                            const SizedBox(width: 20),
                                            Expanded(
                                              child: Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: const [
                                                  ProfileSlider(),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ] else ...[
                                      const ProfileSlider(),
                                    ],
                                    const SizedBox(height: 24),
                                    if (!desktop) ...[
                                      ...financeSection(),
                                      const SizedBox(height: 24),
                                    ],
                                    ...accountCards(),
                                    const SizedBox(height: 24),
                                    ...supportSection(),
                                    if ((_profile?['role'] as String?) ==
                                        'admin') ...[
                                      const SizedBox(height: 12),
                                      adminCard(),
                                    ],
                                    const SizedBox(height: 32),
                                    signOutButton(),
                                  ],
                                ),
                              )
                            : KeyedSubtree(
                                key: const ValueKey('profile-narrow'),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const ProfileSlider(),
                                    const SizedBox(height: 8),
                                    ...messageBanners(),
                                    const SizedBox(height: 8),
                                    ...accountCards(),
                                    const SizedBox(height: 24),
                                    ...financeSection(),
                                    const SizedBox(height: 24),
                                    ...supportSection(),
                                    if ((_profile?['role'] as String?) ==
                                        'admin') ...[
                                      const SizedBox(height: 12),
                                      adminCard(),
                                    ],
                                    const SizedBox(height: 32),
                                    signOutButton(),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Future<void> _loadUsers() async {
    try {
      final res = await supabase
          .from('profiles')
          .select('id, full_name, balance, role');
      if (mounted) {
        setState(() => _users = (res as List).cast<Map<String, dynamic>>());
      }
    } catch (_) {}
  }

  Future<void> _applyAdminBalance() async {
    final email = _adminEmailCtrl.text.trim();
    final amount = double.tryParse(_adminAmountCtrl.text.trim());
    if (email.isEmpty || amount == null) {
      setState(() {
        _adminMessage = 'Email and valid amount required.';
        _adminError = true;
      });
      return;
    }
    setState(() {
      _adminBusy = true;
      _adminMessage = null;
    });
    try {
      await supabase.rpc(
        'admin_update_balance_by_email',
        params: {
          'target_email': email,
          'new_balance': amount,
          'p_reason': 'Admin top-up',
        },
      );
      setState(() {
        _adminMessage = 'Balance updated.';
        _adminError = false;
      });
      await _loadProfile();
      _loadUsers();
    } catch (e) {
      setState(() {
        _adminMessage = 'Error: $e';
        _adminError = true;
      });
    } finally {
      if (mounted) setState(() => _adminBusy = false);
    }
  }

  Future<void> _setUserBalance(Map<String, dynamic> user) async {
    final ctrl = TextEditingController(text: '${user['balance']}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set demo balance'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [NumericTextFormatter(allowDecimal: true)],
          decoration: const InputDecoration(labelText: 'New balance (USD)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final amount = double.tryParse(ctrl.text.trim());
    if (amount == null) return;
    try {
      await supabase.rpc(
        'admin_update_balance',
        params: {
          'target_user_id': user['id'],
          'new_balance': amount,
          'p_reason': 'Admin top-up',
        },
      );
      await _loadProfile();
      _loadUsers();
    } catch (e) {
      if (mounted) {
        showTopToast(context, 'Error: $e');
      }
    }
  }

  String _formatBalance(dynamic balance) {
    if (balance == null) return '0';
    final n = num.tryParse(balance.toString()) ?? 0;
    return n.toStringAsFixed(2);
  }

  String _formatDate(dynamic dateStr) {
    if (dateStr == null) return '—';
    try {
      final dt = DateTime.parse(dateStr.toString()).toLocal();
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    } catch (_) {
      return '—';
    }
  }

  Color? _roleColor(dynamic role) {
    switch (role) {
      case 'admin':
        return Colors.red.shade800;
      case 'deputy':
        return Colors.orange.shade800;
      default:
        return Colors.blue.shade800;
    }
  }
}

// ============================================================
// ۱۰. TradingScreen (با دکمه‌های سفارش)
// ============================================================
class TradingScreen extends StatefulWidget {
  const TradingScreen({super.key});
  @override
  State<TradingScreen> createState() => _TradingScreenState();
}

class _TradingScreenState extends State<TradingScreen> {
  static const _up = Color(0xFF26A69A);
  static const _down = Color(0xFFEF5350);
  String _intervalLabel = '5m';

  late final ChartController _chart;
  late SeriesApi _main;

  final List<CandlestickData> _bars = [];
  Timer? _timer;
  bool _loading = true;
  int _loadId = 0;
  bool _loadingHistory = false;
  bool _noMoreHistory = false;
  MainType _type = MainType.candles;
  PriceScaleMode _mode = PriceScaleMode.normal;
  bool? _dark;
  double? _balance;
  bool _liquidated = false;
  bool _submitting = false;
  late final TextEditingController _sizeCtrl;
  // آخرین متن حجم به تفکیک نماد — برای برگرداندن بعد از تغییر نماد.
  final Map<String, String> _rememberedSizes = {};
  // جلوگیری از درخواست تکراری بارگذاری مشخصات نمادها (حداکثر یک بار).
  bool _instrumentSpecsLoaded = false;
  final _priceCtrl = TextEditingController(text: '0.00');
  final _tpCtrl = TextEditingController(text: '0.00');
  final _slCtrl = TextEditingController(text: '0.00');
  String _orderType = 'market';
  bool _showOrderPanel = false;
  final Map<String, double?> _livePrices = {};
  final Map<String, String> _marketStates = {};
  // آخرین زمان دریافت tick به تفکیک نماد — برای گیت «قیمت تازه»
  final Map<String, DateTime> _lastTickAt = {};
  final BiquoteStreamService _stream = BiquoteStreamService();
  StreamSubscription<Map<String, dynamic>>? _tickSub;
  String? _subscribedSymbol;
  List<OrderModel> _myOrders = [];
  final List<PriceLineApi> _priceLines = []; // خطوطی که باید پاک شوند
  SeriesMarkersPlugin? _historyMarkers; // markers تاریخچه
  // اشتراک realtime روی جدول profiles برای به‌روزرسانی لحظه‌ای موجودی
  RealtimeChannel? _profileChannel;
  StreamSubscription<AuthState>? _authSub;

  num? _hoveredTime;

  @override
  void initState() {
    super.initState();
    _chart = ChartController(
      options: const ChartOptions(
        timeScale: TimeScaleOptions(
          timeVisible: true,
          secondsVisible: false,
          rightOffset: 5,
          barSpacing: 8,
        ),
      ),
    );
    _main = _createMain(_type);
    _chart.subscribeCrosshairMove(_onCrosshairMove);
    _chart.timeScale().subscribeVisibleLogicalRangeChange(_onRangeChange);
    _sizeCtrl = TextEditingController(
      text: _defaultSizeText(selection.asset.symbol),
    );
    _loadInstrumentSpecsFromSupabase();
    selection.addListener(_onAssetChanged);
    _connectStream();
    _startAuthedLoads();
    _load();
    if (supabase.auth.currentSession != null) {
      _loadOrdersForChart().then((_) {
        if (mounted) _renderOrdersOnChart();
      });
    }
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _onHeartbeat());
  }

  /// پیش‌فرض معتبر حجم برای نماد (min_size با دقت گام همان نماد).
  String _defaultSizeText(String symbol) {
    final spec = instrumentSpecFor(symbol);
    if (spec == null) return '0.00';
    return sizeText(spec.minSize, spec.stepSize);
  }

  /// بارگذاری min_size / step_size از جدول `instruments` در Supabase.
  ///
  /// - فقط بعد از احراز هویت اجرا می‌شود؛ قبل از ورود هیچ درخواستی ارسال
  ///   نمی‌شود و پس از ورود توسط `_startAuthedLoads` اجرا می‌شود.
  /// - حداکثر یک بار در هر اجرای برنامه اجرا می‌شود (جلوگیری از درخواست
  ///   تکراری).
  /// - در صورت خطا یا عدم دسترسی خواندن، مقادیر ثابت تأییدشده
  ///   (kInstrumentSpecs) به‌عنوان fallback حفظ می‌شوند.
  /// - پس از بارگذاری موفق، حجم فعلی نماد انتخاب‌شده دوباره با مشخصات تازه
  ///   اعتبارسنجی می‌شود و اگر معتبر نبود به min_size همان نماد برمی‌گردد.
  Future<void> _loadInstrumentSpecsFromSupabase() async {
    if (_instrumentSpecsLoaded) return;
    if (supabase.auth.currentSession == null) return;
    _instrumentSpecsLoaded = true;
    try {
      final res = await supabase
          .from('instruments')
          .select('symbol, min_size, max_size, step_size');
      final specs = <String, InstrumentSpec>{};
      for (final row in res as List) {
        final map = row as Map;
        final sym = map['symbol'] as String?;
        final minSize = (map['min_size'] as num?)?.toDouble();
        final maxSize = (map['max_size'] as num?)?.toDouble();
        final stepSize = (map['step_size'] as num?)?.toDouble();
        if (sym != null &&
            minSize != null &&
            maxSize != null &&
            stepSize != null &&
            minSize > 0 &&
            maxSize > 0 &&
            maxSize >= minSize &&
            stepSize > 0) {
          specs[sym] = InstrumentSpec(
            minSize: minSize,
            maxSize: maxSize,
            stepSize: stepSize,
          );
        }
      }
      if (specs.isNotEmpty) {
        applyRuntimeInstrumentSpecs(specs);
        // اعتبارسنجی مجدد حجم فعلی با مشخصات تازه بارگذاری‌شده.
        final curSymbol = selection.asset.symbol;
        final curSpec = instrumentSpecFor(curSymbol);
        if (curSpec != null) {
          final lots = double.tryParse(_sizeCtrl.text);
          if (lots == null || !isValidSize(lots, curSpec)) {
            _sizeCtrl.text = sizeText(curSpec.minSize, curSpec.stepSize);
            if (mounted) setState(() {});
          }
        }
      }
    } catch (e) {
      debugPrint('_loadInstrumentSpecsFromSupabase failed: $e');
    }
  }

  /// بارگذاری‌های وابسته به حساب کاربری. اگر هنوز وارد نشده باشیم، منتظر
  /// رویداد ورود می‌مانیم تا بلافاصله بعد از ورود اجرا شوند (و قبل از ورود
  /// هیچ درخواستی به Supabase ارسال نمی‌شود).
  void _startAuthedLoads() {
    final signedIn = supabase.auth.currentSession != null;
    _authSub?.cancel();
    _authSub = supabase.auth.onAuthStateChange.listen((auth) {
      final hasSession = auth.session != null;
      if (hasSession && !signedIn && mounted) {
        _loadInstrumentSpecsFromSupabase();
        _loadBalance();
        _setupProfileRealtime();
        _loadOrdersForChart().then((_) {
          if (mounted) _renderOrdersOnChart();
        });
      }
    });
    if (!signedIn) return;
    _loadBalance();
    _setupProfileRealtime();
  }

  Future<void> _loadBalance() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    try {
      final data = await supabase
          .from('profiles')
          .select('balance, liquidated')
          .eq('id', user.id)
          .single();
      if (mounted)
        setState(() {
          _balance = (data['balance'] as num?)?.toDouble();
          _liquidated = data['liquidated'] == true;
        });
    } catch (_) {}
  }

  /// اشتراک realtime روی ردیف profile کاربر — هر تغییر balance/liquidated
  /// بلافاصله در UI منعکس می‌شود (جایگزین تکیه صرف به polling).
  void _setupProfileRealtime() {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    _profileChannel?.unsubscribe();
    _profileChannel = supabase
        .channel('profile-balance-${user.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'profiles',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: user.id,
          ),
          callback: (payload) {
            if (!mounted) return;
            setState(() {
              final row = payload.newRecord;
              final bal = (row['balance'] as num?)?.toDouble();
              if (bal != null) _balance = bal;
              _liquidated = row['liquidated'] == true || _liquidated;
            });
          },
        )
        .subscribe();
  }

  // پردازش سفارش‌های pending (fill/TP-SL/liquidation) صرفاً در موتور C#
  // انجام می‌شود؛ Flutter دیگر process_pending_orders را صدا نمی‌زند.

  static const Duration _maxTickAge = Duration(seconds: 5);

  /// قیمت تنها زمانی «زنده» محسوب می‌شود که اخیراً tick دریافت شده باشد؛
  /// در غیر این صورت ممکن است quote قدیمی به‌عنوان لحظه‌ای نمایش داده شود.
  bool _isFresh(String symbol) {
    final t = _lastTickAt[symbol];
    return t != null && DateTime.now().difference(t) < _maxTickAge;
  }

  bool _canTrade(String symbol) {
    // بدون ورود به حساب، معامله مجاز نیست
    if (supabase.auth.currentSession == null) return false;
    if (_marketStates[symbol] == 'closed') return false;
    // بدون tick زنده و تازه، قیمتی برای ارسال به RPC وجود ندارد.
    if (!_isFresh(symbol)) return false;
    return _livePrices[symbol] != null;
  }

  /// اجرای سفارش با قفل موقت دکمه‌ها؛ تا پایان ثبت سفارش (موفقیت یا خطا)
  /// دکمه Buy/Sell غیرفعال می‌مانند.
  Future<void> _runPlaceOrder(String side) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await _placeOrder(side);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<bool> _placeOrder(
    String side, {
    double? size,
    String orderType = 'market',
    double? price,
    double? takeProfit,
    double? stopLoss,
  }) async {
    if (!_canTrade(selection.asset.symbol)) {
      showTopToast(
        context,
        'Market is closed or price is stale for this symbol',
        info: true,
      );
      return false;
    }
    if (_liquidated) {
      showTopToast(context, 'Account is liquidated. Trading is disabled.');
      return false;
    }
    if (_bars.isEmpty) return false;
    final lots = size ?? double.tryParse(_sizeCtrl.text);
    if (lots == null || lots <= 0) {
      showTopToast(context, 'Enter a valid size');
      return false;
    }
    // اعتبارسنجی اولیه حجم مطابق مشخصات نماد (min_size / step_size)؛
    // اعتبارسنجی نهایی همچنان با RPC place_order است.
    final spec = instrumentSpecFor(selection.asset.symbol);
    if (spec == null) {
      showTopToast(context, 'Unknown symbol. Cannot place order.', info: true);
      return false;
    }
    if (!isValidSize(lots, spec)) {
      showTopToast(
        context,
        'Size must be between ${spec.minSize} and ${spec.maxSize} and a '
        'multiple of ${spec.stepSize}',
        info: true,
      );
      return false;
    }
    if (orderType != 'market') {
      final p = price;
      if (p == null || p <= 0) {
        showTopToast(context, 'Enter a valid price');
        return false;
      }
    }
    // Unique client-supplied id makes the RPC idempotent (retry-safe).
    final clientRequestId = Uuid().v4();
    final params = {
      'p_symbol': selection.asset.symbol,
      'p_side': side,
      'p_size': lots,
      'p_leverage': kDefaultLeverage,
      'p_order_type': orderType,
      'p_pending_price': orderType == 'market' ? null : price,
      'p_take_profit': (takeProfit == null || takeProfit <= 0)
          ? null
          : takeProfit,
      'p_stop_loss': (stopLoss == null || stopLoss <= 0) ? null : stopLoss,
      'p_client_request_id': clientRequestId,
    };
    try {
      dynamic res;
      try {
        res = await supabase.rpc('place_order', params: params);
      } on PostgrestException catch (e) {
        // Market prices come from the Python engine; if none are ready yet,
        // wait briefly and retry once (idempotent via client_request_id).
        if (!e.message.contains('No market price')) rethrow;
        await Future.delayed(const Duration(milliseconds: 900));
        res = await supabase.rpc('place_order', params: params);
      }
      // place_order returns the created order row; rejected rows carry the
      // reason in reject_reason instead of throwing an exception.
      if (res is Map) {
        final status = res['status'] as String?;
        if (status == 'rejected') {
          final reason = res['reject_reason'] as String?;
          final msg = switch (reason) {
            'insufficient_margin' =>
              'Insufficient margin. Reduce your position size.',
            'insufficient_commission' => 'Insufficient balance for commission.',
            _ => 'Order rejected${reason != null ? ': $reason' : ''}',
          };
          if (mounted) showTopToast(context, msg);
          return false;
        }
      }
      if (mounted) {
        showTopToast(context, 'Order placed successfully', ok: true);
      }
      _loadBalance();
      _onHeartbeat();
      return true;
    } catch (e) {
      if (mounted) showTopToast(context, orderErrorMessage(e));
      return false;
    }
  }

  String symbolDisplayName(String symbol) {
    const map = {
      'XAUUSD': 'GOLD',
      'XAGUSD': 'SILVER',
      'BTCUSD': 'BITCOIN',
      'ETHUSD': 'ETHEREUM',
      'EURUSD': 'EUR/USD',
      'GBPUSD': 'GBP/USD',
      'UKOIL': 'BRENT OIL',
      'USOIL': 'WTI OIL',
      'US30': 'DOW JONES',
    };
    return map[symbol] ?? symbol;
  }

  SeriesApi _createMain(MainType type) {
    final format = priceFormatFor(selection.asset.symbol);
    final api = switch (type) {
      MainType.candles => _chart.addCandlestickSeries(
        CandlestickSeriesOptions(borderVisible: false, priceFormat: format),
      ),
      MainType.bars => _chart.addBarSeries(
        BarSeriesOptions(priceFormat: format),
      ),
      MainType.line => _chart.addLineSeries(
        LineSeriesOptions(
          lineWidth: 2,
          lineType: LineType.curved,
          priceFormat: format,
        ),
      ),
      MainType.area => _chart.addAreaSeries(
        AreaSeriesOptions(
          lineColor: const Color(0xFF2962FF),
          topColor: const Color(0x662962FF),
          bottomColor: const Color(0x002962FF),
          lineWidth: 2,
          lastPriceAnimation: LastPriceAnimationMode.continuous,
          priceFormat: format,
        ),
      ),
      MainType.baseline => _chart.addBaselineSeries(
        BaselineSeriesOptions(lineWidth: 2, priceFormat: format),
      ),
    };
    return api;
  }

  SeriesData _mainItem(CandlestickData b) => switch (_type) {
    MainType.candles => b,
    MainType.bars => BarData(
      time: b.time,
      open: b.open,
      high: b.high,
      low: b.low,
      close: b.close,
    ),
    MainType.line => LineData(time: b.time, value: b.close),
    MainType.area => AreaData(time: b.time, value: b.close),
    MainType.baseline => BaselineData(time: b.time, value: b.close),
  };

  void _setMainData() {
    final api = _main;
    final items = _bars.map(_mainItem).toList();
    switch (api) {
      case CandlestickSeriesApi s:
        s.setData(items.cast());
      case BarSeriesApi s:
        s.setData(items.cast());
      case LineSeriesApi s:
        s.setData(items.cast());
      case AreaSeriesApi s:
        s.setData(items.cast());
      case BaselineSeriesApi s:
        s.setData(items.cast());
    }
  }

  void _updateMain(CandlestickData bar) {
    final item = _mainItem(bar);
    switch (_main) {
      case CandlestickSeriesApi s:
        s.update(item as CandlestickData);
      case BarSeriesApi s:
        s.update(item as BarData);
      case LineSeriesApi s:
        s.update(item as LineData);
      case AreaSeriesApi s:
        s.update(item as AreaData);
      case BaselineSeriesApi s:
        s.update(item as BaselineData);
    }
  }

  void _pushAll() {
    _setMainData();
    if (_type == MainType.baseline && _bars.isNotEmpty) {
      final o = (_main as BaselineSeriesApi).options;
      (_main as BaselineSeriesApi).applyOptions(
        o.copyWith(baseValue: _bars[_bars.length ~/ 2].close),
      );
    }
  }

  Future<void> _load() async {
    final myId = ++_loadId;
    setState(() => _loading = true);
    final data = await BiquoteService.fetchCandles(
      symbol: selection.asset.symbol,
      interval: _intervalLabel,
      limit: 500,
    );
    if (!mounted || myId != _loadId) return;
    _bars
      ..clear()
      ..addAll(data.bars);
    _noMoreHistory = false;
    _pushAll();
    _chart.timeScale().scrollToRealTime();
    _renderOrdersOnChart();
    setState(() => _loading = false);
  }

  void _onAssetChanged() {
    final newSymbol = selection.asset.symbol;
    final oldSymbol = _subscribedSymbol;
    if (oldSymbol != null && oldSymbol != newSymbol) {
      _stream.unsubscribe([oldSymbol]);
    }
    _subscribedSymbol = newSymbol;
    // حجم فعلی را برای نماد قبلی به خاطر می‌سپاریم و برای نماد جدید مقدار
    // معتبر (به‌خاطر سپرده‌شده یا پیش‌فرض min_size) برمی‌گردانیم تا هرگز
    // حجم نامعتبر برای نماد جدید ارسال نشود.
    if (oldSymbol != null && oldSymbol != newSymbol) {
      final prevText = _sizeCtrl.text.trim();
      if (prevText.isNotEmpty) _rememberedSizes[oldSymbol] = prevText;
    }
    final spec = instrumentSpecFor(newSymbol);
    final remembered = _rememberedSizes[newSymbol];
    if (remembered != null && spec != null) {
      // قبل از بازیابی، حجم ذخیره‌شده با مشخصات نماد جدید اعتبارسنجی
      // می‌شود؛ نامعتبر بودن منجر به گرد کردن بی‌صدای حجم نمی‌شود و به
      // جای آن min_size همان نماد قرار می‌گیرد.
      final rememberedLots = double.tryParse(remembered);
      if (rememberedLots != null && isValidSize(rememberedLots, spec)) {
        _sizeCtrl.text = remembered.trim();
      } else {
        _sizeCtrl.text = sizeText(spec.minSize, spec.stepSize);
      }
    } else if (spec != null) {
      _sizeCtrl.text = sizeText(spec.minSize, spec.stepSize);
    } else {
      _sizeCtrl.text = '0.00';
    }
    _stream.subscribe([newSymbol]);
    _chart.removeSeries(_main);
    _main = _createMain(_type);
    _bars.clear();
    _hoveredTime = null;
    _load();
    _loadOrdersForChart().then((_) {
      if (mounted) _renderOrdersOnChart();
    });
  }

  Future<void> _onHeartbeat() async {
    if (_loading || _bars.isEmpty) return;
    // فقط تازه‌سازی قیمت‌ها و UI — هیچ منطق اجرایی (fill/TP-SL/
    // liquidation/PnL) در Flutter نیست؛ موتور Python مسئول همه است.
    await _loadBalance();
    await _loadOrdersForChart();
    if (mounted) _renderOrdersOnChart();
  }

  Future<void> _connectStream() async {
    try {
      _tickSub?.cancel();
      _tickSub = _stream.tickStream.listen(_onStreamTick);
      await _stream.connect();
      final sym = selection.asset.symbol;
      _subscribedSymbol = sym;
      await _stream.subscribe([sym]);
    } catch (e) {
      debugPrint('WebSocket connect failed: $e');
    }
  }

  void _onStreamTick(Map<String, dynamic> tick) {
    final symbol = tick['symbol'] as String?;
    if (symbol == null || symbol != selection.asset.symbol) return;

    final state = tick['marketState'] as String?;
    if (state != null) {
      _marketStates[symbol] = state;
    } else if (tick['stale'] == true) {
      _marketStates[symbol] = 'closed';
    }

    final mid =
        (tick['mid'] as num?)?.toDouble() ??
        (((tick['bid'] as num?)?.toDouble() ?? 0) +
                ((tick['ask'] as num?)?.toDouble() ?? 0)) /
            2;
    if (mid <= 0) return;

    _lastTickAt[symbol] = DateTime.now();
    _livePrices[symbol] = mid;
    _applyTickToChart(mid);
  }

  void _applyTickToChart(double price) {
    if (_bars.isEmpty || _loading) return;

    final last = _bars.last;
    final bar = mergeTick(last, price, _intervalLabel);
    if (bar == null) return;
    final newBar = bar.time != last.time;
    if (newBar) {
      _bars.add(bar);
    } else {
      _bars[_bars.length - 1] = bar;
    }
    _updateMain(bar);
    if (_hoveredTime == null && mounted) setState(() {});
  }

  /// بارگذاری سفارش‌های کاربر برای نمایش روی چارت
  Future<void> _loadOrdersForChart() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    try {
      final res = await supabase.rpc('get_orders', params: {'p_status': null});
      if (!mounted) return;
      setState(() {
        _myOrders = (res as List).map((e) => OrderModel.fromJson(e)).toList();
      });
    } catch (e) {
      debugPrint('_loadOrdersForChart failed: $e');
    }
  }

  /// رسم خطوط و markers فقط برای سفارش‌های باز (open)
  void _renderOrdersOnChart() {
    // ۱. پاک کردن خطوط و markerهای قبلی
    for (final line in _priceLines) {
      try {
        _main.removePriceLine(line);
      } catch (_) {}
    }
    _priceLines.clear();
    _historyMarkers?.detach();
    _historyMarkers = null;

    // ۲. اگه کندلی نداریم، کاری نکن
    if (_bars.isEmpty) return;

    // ۳. فیلتر فقط سفارش‌های باز (open) نماد فعال
    final symbol = selection.asset.symbol;
    final openOrders = _myOrders
        .where((o) => o.symbol == symbol && o.status == 'open')
        .toList();

    if (openOrders.isEmpty) return;

    // ۴. افزودن خطوط افقی و marker برای هر سفارش باز
    final markers = <SeriesMarker>[];
    final chartFirstTime = _bars.first.time.toInt();
    final chartLastTime = _bars.last.time.toInt();

    for (final o in openOrders) {
      final isBuy = o.side == 'buy';
      final mainColor = isBuy
          ? const Color(0xFF26A69A)
          : const Color(0xFFEF5350);

      // خط entry_price (فقط وقتی قیمت ورود واقعی موجود باشد)
      if (o.entryPrice != null) {
        _priceLines.add(
          _main.createPriceLine(
            PriceLineOptions(
              price: o.entryPrice!,
              color: mainColor,
              lineWidth: 2,
              lineStyle: LineStyle.solid,
              axisLabelVisible: true,
              title:
                  '${isBuy ? "BUY" : "SELL"} ${formatSizeFor(o.symbol, o.size)}',
            ),
          ),
        );
      }

      // خط SL (خط‌چین قرمز)
      if (o.stopLoss != null) {
        _priceLines.add(
          _main.createPriceLine(
            PriceLineOptions(
              price: o.stopLoss!,
              color: const Color(0xFFEF5350),
              lineWidth: 1,
              lineStyle: LineStyle.dashed,
              axisLabelVisible: true,
              title: 'SL',
            ),
          ),
        );
      }

      // خط TP (خط‌چین سبز)
      if (o.takeProfit != null) {
        _priceLines.add(
          _main.createPriceLine(
            PriceLineOptions(
              price: o.takeProfit!,
              color: const Color(0xFF26A69A),
              lineWidth: 1,
              lineStyle: LineStyle.dashed,
              axisLabelVisible: true,
              title: 'TP',
            ),
          ),
        );
      }

      // marker نقطه ورود (روی کندلِ opened_at) — فقط وقتی زمان ساخت موجود باشد
      final openMs = o.createdAt?.toUtc().millisecondsSinceEpoch;
      if (openMs != null) {
        final openTime = _nearestBarTime(
          openMs ~/ 1000,
          chartFirstTime,
          chartLastTime,
        );
        if (openTime != null) {
          markers.add(
            SeriesMarker(
              time: openTime,
              position: isBuy
                  ? SeriesMarkerPosition.belowBar
                  : SeriesMarkerPosition.aboveBar,
              shape: isBuy
                  ? SeriesMarkerShape.arrowUp
                  : SeriesMarkerShape.arrowDown,
              color: isBuy ? const Color(0xFF26A69A) : const Color(0xFFEF5350),
              text: '${isBuy ? "B" : "S"} ${formatSizeFor(o.symbol, o.size)}',
            ),
          );
        }
      }
    }

    if (markers.isNotEmpty) {
      _historyMarkers = createSeriesMarkers(_main);
      _historyMarkers!.setMarkers(markers);
    }
  }

  /// نزدیک‌ترین زمان کندل به timestamp داده‌شده
  int? _nearestBarTime(int ts, int firstTime, int lastTime) {
    if (_bars.isEmpty) return null;
    if (ts < firstTime || ts > lastTime) {
      // بیرون از بازه کندل‌ها — نزدیک‌ترین سر
      return ts < firstTime
          ? _bars.first.time.toInt()
          : _bars.last.time.toInt();
    }
    // نزدیک‌ترین کندل
    int closest = _bars.first.time.toInt();
    int minDiff = (closest - ts).abs();
    for (final b in _bars) {
      final t = b.time.toInt();
      final d = (t - ts).abs();
      if (d < minDiff) {
        minDiff = d;
        closest = t;
      }
    }
    return closest;
  }

  void _onRangeChange(LogicalRange? range) {
    if (range == null ||
        _loadingHistory ||
        _noMoreHistory ||
        _loading ||
        _bars.isEmpty)
      return;
    final info = _main.barsInLogicalRange(range);
    if (info == null || info.barsBefore > 20) return;
    if (_bars.length >= 5000) {
      _noMoreHistory = true;
      return;
    }
    _loadingHistory = true;
    final myId = _loadId;
    final symbol = selection.asset.symbol;
    BiquoteService.fetchCandles(
      symbol: symbol,
      interval: _intervalLabel,
      limit: math.min(_bars.length + 500, 5000),
    ).then((data) {
      _loadingHistory = false;
      if (!mounted || myId != _loadId || _bars.isEmpty) return;
      final firstTime = _bars.first.time;
      final older = <int>[
        for (var i = 0; i < data.bars.length; i++)
          if (data.bars[i].time < firstTime) i,
      ];
      if (older.isEmpty) {
        _noMoreHistory = true;
        return;
      }
      _bars.insertAll(0, [for (final i in older) data.bars[i]]);
      _pushAll();
    });
  }

  void _onCrosshairMove(ChartEventParams p) =>
      setState(() => _hoveredTime = p.time);

  void _switchType(MainType type) {
    if (type == _type) return;
    _chart.removeSeries(_main);
    setState(() => _type = type);
    _main = _createMain(type);
    _pushAll();
  }

  /// تغییر تایم‌فریم و بارگذاری مجدد کندل‌ها
  Future<void> _changeInterval(String newInterval) async {
    if (newInterval == _intervalLabel) return;
    setState(() => _intervalLabel = newInterval);
    await _load();
  }

  void _switchMode(PriceScaleMode mode) {
    setState(() => _mode = mode);
    final scale = _chart.priceScale();
    scale.applyOptions(scale.options.copyWith(mode: mode));
  }

  void _applyTheme(bool dark) {
    final bg = dark ? const Color(0xFF131722) : Colors.white;
    final text = dark ? const Color(0xFFD1D4DC) : const Color(0xFF191919);
    final grid = dark ? const Color(0xFF2A2E39) : const Color(0xFFEFF2F5);
    final border = dark ? const Color(0xFF2A2E39) : const Color(0xFFD6DCDE);
    final label = dark ? const Color(0xFF363A45) : const Color(0xFF131722);
    final o = _chart.options;
    _chart.applyOptions(
      o.copyWith(
        layout: o.layout.copyWith(
          backgroundColor: bg,
          textColor: text,
          panes: PaneOptions(separatorColor: border),
        ),
        crosshair: o.crosshair.copyWith(
          vertLine: o.crosshair.vertLine.copyWith(labelBackgroundColor: label),
          horzLine: o.crosshair.horzLine.copyWith(labelBackgroundColor: label),
        ),
        grid: GridOptions(
          vertLines: GridLineOptions(color: grid),
          horzLines: GridLineOptions(color: grid),
        ),
        rightPriceScale: o.rightPriceScale.copyWith(
          borderColor: border,
          mode: _mode,
        ),
        timeScale: o.timeScale.copyWith(borderColor: border),
      ),
    );
    _chart
        .priceScale('right', 1)
        .applyOptions(
          _chart
              .priceScale('right', 1)
              .options
              .copyWith(
                mode: PriceScaleMode.normal,
                scaleMargins: const ScaleMargins(top: 0.1, bottom: 0.1),
              ),
        );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_dark != dark) {
      _dark = dark;
      _applyTheme(dark);
    }
  }

  @override
  void dispose() {
    selection.removeListener(_onAssetChanged);
    _timer?.cancel();
    _tickSub?.cancel();
    _authSub?.cancel();
    _profileChannel?.unsubscribe();
    // _stream.dispose(); → حذف شد: سرویس Singleton است و اتصال
    // WebSocket مشترک نباید با dispose شدن یک صفحه قطع شود.
    _chart.dispose();
    _sizeCtrl.dispose();
    _priceCtrl.dispose();
    _tpCtrl.dispose();
    _slCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasBars = _bars.isNotEmpty;
    final index = !hasBars
        ? -1
        : (_hoveredTime == null
              ? _bars.length - 1
              : _bars.indexWhere((b) => b.time == _hoveredTime));
    final i = index < 0 ? _bars.length - 1 : index;
    final bar = hasBars ? _bars[i] : null;
    final color = (bar?.isUp ?? true) ? _up : _down;
    final dark = _dark ?? false;
    final precision = pricePrecision(selection.asset.symbol);

    final bg = _chart.options.layout.backgroundColor;

    Widget chartBody() => Stack(
      children: [
        SwmChart(controller: _chart),
        if (_loading) const Center(child: CircularProgressIndicator()),
      ],
    );

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, cons) {
            final header = _buildTrendoHeader(
              context,
              bar,
              color,
              precision,
              dark,
            );
            final tradeBar = _showOrderPanel
                ? _buildOrderPanel(context, precision)
                : _buildTradeBar(context, precision);
            return Column(
              children: [
                header,
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: chartBody(),
                  ),
                ),
                tradeBar,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTrendoHeader(
    BuildContext context,
    CandlestickData? bar,
    Color color,
    int precision,
    bool dark,
  ) {
    final asset = selection.asset;
    final textColor = _chart.options.layout.textColor;
    // final divider = Theme.of(context).dividerColor;
    return Container(
      decoration: BoxDecoration(
        color: _chart.options.layout.backgroundColor,
        //border: Border(bottom: BorderSide(color: divider)),
      ),
      child: SizedBox(
        height: 46,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(right: 10),
          child: Row(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.candlestick_chart,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        asset.symbol,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        asset.displayName,
                        style: TextStyle(
                          fontSize: 12,
                          color: textColor.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PopupMenuButton<String>(
                        tooltip: 'Timeframe',
                        initialValue: _intervalLabel,
                        onSelected: _changeInterval,
                        itemBuilder: (_) => [
                          for (final i in const [
                            '1m',
                            '3m',
                            '5m',
                            '15m',
                            '30m',
                            '1h',
                            '2h',
                            '4h',
                            '6h',
                            '8h',
                            '12h',
                            '1D',
                          ])
                            PopupMenuItem(value: i, child: Text(i)),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: textColor.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _intervalLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: textColor,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.arrow_drop_down,
                                size: 14,
                                color: textColor,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      _Legend('O', bar?.open ?? 0, color, precision),
                      const SizedBox(width: 10),
                      _Legend('H', bar?.high ?? 0, color, precision),
                      const SizedBox(width: 10),
                      _Legend('L', bar?.low ?? 0, color, precision),
                      const SizedBox(width: 10),
                      _Legend('C', bar?.close ?? 0, color, precision),
                    ],
                  ),
                ],
              ),
              IconButton(
                tooltip: 'New Order',
                icon: Icon(
                  _showOrderPanel ? Icons.close : Icons.add_circle_outline,
                  size: 20,
                  color: textColor,
                ),
                onPressed: () =>
                    setState(() => _showOrderPanel = !_showOrderPanel),
              ),
              PopupMenuButton<PriceScaleMode>(
                tooltip: 'Price scale mode',
                icon: Icon(Icons.straighten, size: 20, color: textColor),
                initialValue: _mode,
                onSelected: _switchMode,
                itemBuilder: (_) => [
                  for (final m in PriceScaleMode.values)
                    PopupMenuItem(value: m, child: Text(m.name)),
                ],
              ),
              IconButton(
                tooltip: 'Fit content',
                icon: Icon(Icons.fit_screen, size: 20, color: textColor),
                onPressed: () => _chart.timeScale().fitContent(),
              ),
              IconButton(
                tooltip: 'Go to real time',
                icon: Icon(Icons.last_page, size: 20, color: textColor),
                onPressed: () => _chart.timeScale().scrollToRealTime(),
              ),
              IconButton(
                tooltip: 'Theme',
                icon: Icon(
                  dark ? Icons.light_mode : Icons.dark_mode,
                  size: 20,
                  color: textColor,
                ),
                onPressed: () {
                  setState(() => _dark = !dark);
                  _applyTheme(!dark);
                },
              ),
              PopupMenuButton<MainType>(
                tooltip: 'Series type',
                icon: Icon(Icons.candlestick_chart, size: 20, color: textColor),
                initialValue: _type,
                onSelected: _switchType,
                itemBuilder: (_) => [
                  for (final t in MainType.values)
                    PopupMenuItem(value: t, child: Text(t.name)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Compact trade bar rendered below the chart: market BUY / SELL with a
  /// Lots field (stepping by the instrument step_size) in between, plus
  /// symbol price and balance.
  Widget _buildTradeBar(BuildContext context, int precision) {
    final surface = Theme.of(context).colorScheme.surface;
    final divider = Theme.of(context).dividerColor;
    final symbol = selection.asset.symbol;
    final price =
        _livePrices[symbol] ?? (_bars.isEmpty ? null : _bars.last.close);
    final lots = double.tryParse(_sizeCtrl.text);
    final estCommission = lots == null
        ? null
        : commissionEstimateOrNull(symbol, lots);
    return Container(
      decoration: BoxDecoration(
        color: surface,
        border: Border(top: BorderSide(color: divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 5, 14, 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        symbolDisplayName(symbol),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        price == null ? '—' : price.toStringAsFixed(precision),
                        style: TextStyle(fontSize: 12, color: kGreyText),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Balance',
                      style: TextStyle(fontSize: 11, color: kGreyText),
                    ),
                    Text(
                      '\$${(_balance ?? 0).toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (_liquidated)
                      Text(
                        'Liquidated',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.red.shade400,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF26A69A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 20.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed:
                        _canTrade(selection.asset.symbol) &&
                            !_liquidated &&
                            !_submitting
                        ? () => _runPlaceOrder('buy')
                        : null,
                    child: const Text(
                      'BUY',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Decrease size by one step',
                          icon: const Icon(
                            Icons.remove_circle_outline,
                            size: 22,
                          ),
                          onPressed: () => _stepSize(-1),
                        ),
                        SizedBox(
                          width: 84,
                          child: TextField(
                            controller: _sizeCtrl,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: const [
                              NumericTextFormatter(allowDecimal: true),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Lots',
                              isDense: true,
                            ),
                            onChanged: (v) {
                              _rememberedSizes[selection.asset.symbol] = v;
                              setState(() {});
                            },
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Increase size by one step',
                          icon: const Icon(Icons.add_circle_outline, size: 22),
                          onPressed: () => _stepSize(1),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      estCommission == null
                          ? 'Estimated Commission: —'
                          : 'Estimated Commission: \$${estCommission.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 11, color: kGreyText),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEF5350),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 20.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed:
                        _canTrade(selection.asset.symbol) &&
                            !_liquidated &&
                            !_submitting
                        ? () => _runPlaceOrder('sell')
                        : null,
                    child: const Text(
                      'SELL',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Adds [steps] (signed count of instrument steps) to the Lots field,
  /// never going below min_size. The stepper buttons pass ±1 (one full step).
  void _stepSize(int steps) {
    final spec = instrumentSpecFor(selection.asset.symbol);
    if (spec == null) return;
    final cur = double.tryParse(_sizeCtrl.text) ?? 0;
    final next = stepFrom(cur, steps, spec);
    _sizeCtrl.text = sizeText(next, spec.stepSize);
    _rememberedSizes[selection.asset.symbol] = _sizeCtrl.text;
    setState(() {});
  }

  /// Submits the order using the selected order type and panel fields.
  /// The UI uses combined labels (Buy Limit / Sell Stop ...) but the RPC
  /// expects a plain type ('market' | 'limit' | 'stop') plus a separate side.
  Future<void> _submitOrder() async {
    if (_submitting) return;
    final t = _orderType;
    final (realType, side) = switch (t) {
      'buy_limit' => ('limit', 'buy'),
      'sell_limit' => ('limit', 'sell'),
      'buy_stop' => ('stop', 'buy'),
      'sell_stop' => ('stop', 'sell'),
      _ => ('market', 'buy'),
    };
    setState(() => _submitting = true);
    try {
      final ok = await _placeOrder(
        side,
        size: double.tryParse(_sizeCtrl.text),
        orderType: realType,
        price: double.tryParse(_priceCtrl.text),
        takeProfit: double.tryParse(_tpCtrl.text),
        stopLoss: double.tryParse(_slCtrl.text),
      );
      if (ok && mounted) setState(() => _showOrderPanel = false);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Steps an arbitrary numeric field by delta, clamped at [min], and
  /// formatted with [precision] decimals.
  void _stepCtrl(
    TextEditingController ctrl,
    double delta, {
    required int precision,
    double min = 0,
    double max = double.infinity,
  }) {
    var v = double.tryParse(ctrl.text) ?? 0;
    if (v > max) v = max;
    v += delta;
    if (v < min) v = min;
    if (v > max) v = max;
    ctrl.text = v.toStringAsFixed(precision);
    setState(() {});
  }

  /// Fills a field with the current live market price of the asset.
  Future<void> _applyLivePrice(
    TextEditingController ctrl,
    int precision,
  ) async {
    final p = await BiquoteService.fetchLatestPrice(selection.asset.symbol);
    if (!mounted) return;
    if (p != null) {
      ctrl.text = p.toStringAsFixed(precision);
      setState(() {});
    } else {
      showTopToast(context, 'Could not fetch live price');
    }
  }

  Widget _buildOrderPanel(BuildContext context, int precision) {
    final symbol = selection.asset.symbol;
    final spec = instrumentSpecFor(symbol);
    final lastPrice =
        _livePrices[symbol] ?? (_bars.isEmpty ? null : _bars.last.close);
    final showPrice = _orderType != 'market';
    final isBuy = !(_orderType.startsWith('sell'));

    // رنگ‌های تم ترندو
    const bgColor = Color(0xFF131722);
    const panelColor = Color(0xFF1E222D);
    const green = Color(0xFF26A69A);
    const red = Color(0xFFEF5350);
    const textColor = Colors.white;
    const greyText = Color(0xFF787B86);

    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 12),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          color: greyText,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    Widget numRow(
      TextEditingController ctrl, {
      required int fieldPrecision,
      double step = 0.01,
      double min = 0,
      double max = double.infinity,
      bool livePlus = false,
      ValueChanged<String>? onChanged,
    }) {
      return Container(
        decoration: BoxDecoration(
          color: panelColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF2A2E39)),
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.remove, size: 18, color: textColor),
              onPressed: () => _stepCtrl(
                ctrl,
                -step,
                precision: fieldPrecision,
                min: min,
                max: max,
              ),
            ),
            Expanded(
              child: TextField(
                controller: ctrl,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: const [
                  NumericTextFormatter(allowDecimal: true),
                ],
                style: const TextStyle(
                  color: textColor,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: onChanged,
              ),
            ),
            IconButton(
              icon: Icon(
                livePlus ? Icons.sync : Icons.add,
                size: 18,
                color: textColor,
              ),
              onPressed: livePlus
                  ? () => _applyLivePrice(ctrl, fieldPrecision)
                  : () => _stepCtrl(
                      ctrl,
                      step,
                      precision: fieldPrecision,
                      min: min,
                      max: max,
                    ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(color: bgColor),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.6,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // --- هدر نماد ---
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: selection.asset.color.withValues(alpha: 0.2),
                  child: Icon(
                    selection.asset.icon,
                    size: 18,
                    color: selection.asset.color,
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      symbolDisplayName(symbol),
                      style: const TextStyle(
                        color: textColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      symbol,
                      style: const TextStyle(color: greyText, fontSize: 12),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),

            // --- انتخاب نوع سفارش ---
            DropdownButtonFormField<String>(
              initialValue: _orderType,
              dropdownColor: panelColor,
              icon: const Icon(Icons.keyboard_arrow_down, color: textColor),
              decoration: InputDecoration(
                filled: true,
                fillColor: panelColor,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
              style: const TextStyle(color: textColor, fontSize: 13),
              items: const [
                DropdownMenuItem(
                  value: 'market',
                  child: Text('Market Execution'),
                ),
                DropdownMenuItem(value: 'buy_limit', child: Text('Buy Limit')),
                DropdownMenuItem(
                  value: 'sell_limit',
                  child: Text('Sell Limit'),
                ),
                DropdownMenuItem(value: 'buy_stop', child: Text('Buy Stop')),
                DropdownMenuItem(value: 'sell_stop', child: Text('Sell Stop')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _orderType = v);
              },
            ),

            // --- Bid / Ask ---
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: red.withValues(alpha: 0.5)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Bid',
                          style: TextStyle(color: red, fontSize: 11),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          lastPrice?.toStringAsFixed(precision) ?? '—',
                          style: const TextStyle(
                            color: textColor,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: green.withValues(alpha: 0.5)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Ask',
                          style: TextStyle(color: green, fontSize: 11),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          lastPrice != null
                              ? (lastPrice + 0.10).toStringAsFixed(precision)
                              : '—',
                          style: const TextStyle(
                            color: textColor,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // --- فیلدها ---
            if (showPrice) ...[
              label('Price'),
              numRow(_priceCtrl, fieldPrecision: precision, livePlus: true),
            ],
            label('Take profit'),
            numRow(_tpCtrl, fieldPrecision: precision, livePlus: true),
            label('Stop loss'),
            numRow(_slCtrl, fieldPrecision: precision, livePlus: true),
            label('Size:'),
            numRow(
              _sizeCtrl,
              fieldPrecision: spec == null ? 2 : decimalsForStep(spec.stepSize),
              step: spec?.stepSize ?? 0,
              min: spec?.minSize ?? 0,
              max: spec?.maxSize ?? double.infinity,
              onChanged: (v) {
                _rememberedSizes[symbol] = v;
                setState(() {});
              },
            ),

            // --- دکمه Place ---
            const SizedBox(height: 24),
            SizedBox(
              height: 50,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: isBuy ? green : red,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: _submitting ? null : _submitOrder,
                child: Text(
                  'Place',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.value, this.color, this.precision);
  final String label;
  final double value;
  final Color color;
  final int precision;
  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$label ', style: TextStyle(fontSize: 9)),
          TextSpan(
            text: value.toStringAsFixed(precision),
            style: TextStyle(color: color, fontSize: 9),
          ),
        ],
      ),
    );
  }
}

enum MainType { candles, bars, line, area, baseline }

List<double?> rsi(List<double> closes, [int period = 14]) {
  final out = List<double?>.filled(closes.length, null);
  if (closes.length <= period) return out;
  var gain = 0.0, loss = 0.0;
  for (var i = 1; i <= period; i++) {
    final d = closes[i] - closes[i - 1];
    if (d > 0)
      gain += d;
    else
      loss -= d;
  }
  gain /= period;
  loss /= period;
  out[period] = loss == 0 ? 100 : 100 - 100 / (1 + gain / loss);
  for (var i = period + 1; i < closes.length; i++) {
    final d = closes[i] - closes[i - 1];
    gain = (gain * (period - 1) + math.max(d, 0)) / period;
    loss = (loss * (period - 1) + math.max(-d, 0)) / period;
    out[i] = loss == 0 ? 100 : 100 - 100 / (1 + gain / loss);
  }
  return out;
}

List<double?> sma(List<double> closes, int period) {
  final out = List<double?>.filled(closes.length, null);
  var sum = 0.0;
  for (var i = 0; i < closes.length; i++) {
    sum += closes[i];
    if (i >= period) sum -= closes[i - period];
    if (i >= period - 1) out[i] = sum / period;
  }
  return out;
}

// ============================================================
// 8. Watchlist tab
// ============================================================
class WatchlistScreen extends StatefulWidget {
  const WatchlistScreen({super.key});
  @override
  State<WatchlistScreen> createState() => _WatchlistScreenState();
}

class _WatchlistScreenState extends State<WatchlistScreen> {
  final Map<String, List<double>> _prices = {};
  final Map<String, double> _last = {};
  final Map<String, String> _marketStates = {};
  final BiquoteStreamService _stream = BiquoteStreamService();
  StreamSubscription<Map<String, dynamic>>? _tickSub;
  Timer? _sparkTimer;

  @override
  void initState() {
    super.initState();
    selection.addListener(_onSelection);
    _loadSparklines();
    _connectStream();
    _sparkTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _loadSparklines(),
    );
  }

  void _onSelection() => setState(() {});

  Future<void> _loadSparklines() async {
    await Future.wait([
      for (final a in kAssets)
        BiquoteService.fetchCandles(
          symbol: a.symbol,
          interval: '30m',
          limit: 48,
        ).then((data) {
          if (data.bars.length < 2 || !mounted) return;
          setState(
            () => _prices[a.symbol] = [for (final b in data.bars) b.close],
          );
        }),
    ]);
  }

  Future<void> _connectStream() async {
    try {
      _tickSub?.cancel();
      _tickSub = _stream.tickStream.listen((tick) {
        final symbol = tick['symbol'] as String?;
        if (symbol == null) return;
        final state = tick['marketState'] as String?;
        if (state != null) {
          _marketStates[symbol] = state;
        } else if (tick['stale'] == true) {
          _marketStates[symbol] = 'closed';
        }
        final mid = (tick['mid'] as num?)?.toDouble();
        if (mid != null && mid > 0 && mounted) {
          setState(() => _last[symbol] = mid);
        }
      });
      await _stream.connect();
      await _stream.subscribe(kAssets.map((a) => a.symbol).toList());
    } catch (e) {
      debugPrint('Watchlist stream failed: $e');
    }
  }

  @override
  void dispose() {
    selection.removeListener(_onSelection);
    _tickSub?.cancel();
    // _stream.dispose(); → حذف شد: سرویس Singleton است و اتصال
    // WebSocket مشترک نباید با dispose شدن یک صفحه قطع شود.
    _sparkTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = selection.asset;
    final selectedIndex = kAssets.indexWhere(
      (a) => a.symbol == selected.symbol,
    );
    final selectedPrice =
        _last[selected.symbol] ?? _prices[selected.symbol]?.last;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        Center(
          child: SwmDonut(
            size: 200,
            innerRadius: 62,
            thickness: 26,
            slices: [
              for (final a in kAssets) SwmDonutSlice(value: 1, color: a.color),
            ],
            selected: selectedIndex,
            onSelect: (i) {
              if (i != null) selection.select(kAssets[i]);
            },
            center: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(selected.symbol, style: theme.textTheme.titleMedium),
                Text(
                  selectedPrice == null
                      ? '---'
                      : selectedPrice.toStringAsFixed(
                          pricePrecision(selected.symbol),
                        ),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final a in kAssets) _row(context, a),
      ],
    );
  }

  Widget _row(BuildContext context, Asset a) {
    final theme = Theme.of(context);
    final prices = _prices[a.symbol];
    final price = _last[a.symbol] ?? prices?.last;
    Widget trailing;
    if (prices == null || price == null) {
      trailing = const Text('---');
    } else {
      final change = (price - prices.first) / prices.first * 100;
      final up = change >= 0;
      final color = up ? kSparklineUpColor : kSparklineDownColor;
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwmSparkline(
            values: prices,
            width: 90,
            height: 32,
            baseline: prices.first,
            curved: true,
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  price.toStringAsFixed(pricePrecision(a.symbol)),
                  style: theme.textTheme.bodyMedium,
                ),
                Text(
                  '${up ? '+' : ''}${change.toStringAsFixed(2)}%',
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
                if (_marketStates[a.symbol] == 'closed')
                  Text(
                    'Closed',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.orange,
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }
    return ListTile(
      selected: a.symbol == selection.asset.symbol,
      selectedTileColor: theme.colorScheme.primary.withValues(alpha: 0.08),
      onTap: () => selection.select(a),
      leading: CircleAvatar(
        radius: 19,
        backgroundColor: a.color.withValues(alpha: 0.14),
        child: ClipOval(
          child: a.quoteImageUrl == null
              ? Image.network(
                  a.imageUrl,
                  width: 36,
                  height: 36,
                  cacheWidth: 72,
                  cacheHeight: 72,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      Icon(a.icon, size: 20, color: a.color),
                )
              : SizedBox(
                  width: 36,
                  height: 36,
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned(
                        left: -2,
                        top: 6,
                        child: ClipOval(
                          child: Image.network(
                            a.imageUrl,
                            width: 25,
                            height: 25,
                            cacheWidth: 50,
                            cacheHeight: 50,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                Icon(a.icon, size: 20, color: a.color),
                          ),
                        ),
                      ),
                      Positioned(
                        right: -2,
                        bottom: 6,
                        child: ClipOval(
                          child: Image.network(
                            a.quoteImageUrl!,
                            width: 25,
                            height: 25,
                            cacheWidth: 50,
                            cacheHeight: 50,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.attach_money,
                              size: 16,
                              color: a.color,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
      minLeadingWidth: 38,
      title: Text(
        a.symbol,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(a.displayName),
      trailing: trailing,
    );
  }
}

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<OrderModel> _orders = [];
  bool _loading = true;
  String _timeFilter = 'all'; // all | today | week | month | threemonths
  RealtimeChannel? _realtimeChannel;
  bool _loggedIn = false;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    _loggedIn = supabase.auth.currentSession != null;
    _authSub = supabase.auth.onAuthStateChange.listen((auth) {
      if (!mounted) return;
      final hasSession = auth.session != null;
      if (hasSession == _loggedIn) return;
      setState(() => _loggedIn = hasSession);
      if (hasSession) {
        _loadOrders();
        _setupRealtime();
      } else {
        _realtimeChannel?.unsubscribe();
        _realtimeChannel = null;
        setState(() {
          _orders = [];
          _loading = false;
        });
      }
    });
    if (_loggedIn) {
      _loadOrders();
      _setupRealtime();
    }
  }

  @override
  void dispose() {
    _realtimeChannel?.unsubscribe();
    _authSub?.cancel();
    super.dispose();
  }

  void _setupRealtime() {
    _realtimeChannel = supabase
        .channel('public:orders')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'orders',
          callback: (payload) {
            _loadOrders();
          },
        )
        .subscribe();
  }

  Future<void> _loadOrders() async {
    if (supabase.auth.currentUser == null) {
      setState(() {
        _orders = [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await supabase.rpc('get_orders', params: {'p_status': null});
      setState(() {
        _orders = (res as List).map((e) => OrderModel.fromJson(e)).toList();
        _loading = false;
      });
    } catch (e) {
      debugPrint('Error loading orders: $e');
      setState(() => _loading = false);
    }
  }

  Future<void> _closeOrder(OrderModel order) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Close ${order.symbol}'),
        content: const Text('Close at current market price (server-side).'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Close Order'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await supabase.rpc('close_order', params: {'p_order_id': order.id});
        if (mounted) {
          showTopToast(context, 'Close request sent to engine', ok: true);
        }
        _loadOrders();
      } catch (e) {
        if (mounted) {
          showTopToast(context, orderErrorMessage(e));
        }
      }
    }
  }

  Future<void> _cancelOrder(OrderModel order) async {
    try {
      await supabase.rpc('cancel_order', params: {'p_id': order.id});
      _loadOrders();
    } catch (e) {
      if (mounted) {
        showTopToast(context, orderErrorMessage(e));
      }
    }
  }

  Future<void> _editOrder(OrderModel order) async {
    // تعریف کنترلرها در ابتدای متد برای جلوگیری از خطای Undefined
    final tpCtrl = TextEditingController(
      text: order.takeProfit?.toString() ?? '',
    );
    final slCtrl = TextEditingController(
      text: order.stopLoss?.toString() ?? '',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${order.symbol}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: tpCtrl,
              decoration: const InputDecoration(labelText: 'Take Profit'),
              keyboardType: TextInputType.number,
              inputFormatters: const [NumericTextFormatter()],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: slCtrl,
              decoration: const InputDecoration(labelText: 'Stop Loss'),
              keyboardType: TextInputType.number,
              inputFormatters: const [NumericTextFormatter()],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        // اصلاح نام پارامترها برای هماهنگی با تابع دیتابیس
        await supabase.rpc(
          'edit_order',
          params: {
            'p_order_id': order.id,
            'p_take_profit': tpCtrl.text.isEmpty
                ? null
                : double.parse(tpCtrl.text),
            'p_stop_loss': slCtrl.text.isEmpty
                ? null
                : double.parse(slCtrl.text),
          },
        );
        _loadOrders();
      } catch (e) {
        if (mounted) {
          showTopToast(context, orderErrorMessage(e));
        }
      }
    }
  }

  @override
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final visible = _orders
        .where((o) => _matchesTime(o.createdAt, now))
        .toList();
    final closed = visible.where((o) => o.status == 'closed').toList();
    final totalProfit = closed.fold<double>(0, (s, o) => s + (o.pnl ?? 0));
    final bySymbol = <String, double>{};
    for (final o in closed) {
      bySymbol[o.symbol] = (bySymbol[o.symbol] ?? 0) + (o.pnl ?? 0);
    }
    const upColor = Color(0xFF26A69A);
    const downColor = Color(0xFFEF5350);

    if (!_loggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('History')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 48, color: Colors.white24),
              const SizedBox(height: 16),
              const Text(
                'Please sign in to view your order history',
                style: TextStyle(color: Colors.white70, fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: Column(
        children: [
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (final f in const [
                  ('all', 'All'),
                  ('today', 'Today'),
                  ('week', 'Week'),
                  ('month', 'Month'),
                  ('threemonths', '3 months'),
                ]) ...[
                  ChoiceChip(
                    label: Text(f.$2, style: const TextStyle(fontSize: 12)),
                    selected: _timeFilter == f.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _timeFilter = f.$1),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kCardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kBorderColor),
              ),
              child: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total profit',
                        style: TextStyle(fontSize: 12, color: kGreyText),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${totalProfit >= 0 ? '+' : ''}\$${totalProfit.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: totalProfit >= 0 ? upColor : downColor,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (_loading)
                    const CircularProgressIndicator(strokeWidth: 2)
                  else
                    Text(
                      '${visible.length} trades',
                      style: TextStyle(fontSize: 12, color: kGreyText),
                    ),
                ],
              ),
            ),
          ),
          if (bySymbol.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Symbols',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  for (final e in bySymbol.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Text(
                            _symName(e.key),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: kGreyText.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              e.key.toLowerCase(),
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${e.value >= 0 ? '+' : ''}\$${e.value.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: e.value >= 0 ? upColor : downColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : visible.isEmpty
                ? const Center(child: Text('No orders found'))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 8, bottom: 16),
                    itemCount: visible.length,
                    itemBuilder: (ctx, i) {
                      final o = visible[i];
                      final pnl = o.status == 'closed' ? o.pnl : null;
                      final pnlColor = (pnl ?? 0) >= 0 ? upColor : downColor;
                      final statusColor = o.status == 'closed'
                          ? upColor
                          : o.status == 'cancelled'
                          ? Colors.grey
                          : Theme.of(context).colorScheme.primary;
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    _fmtDate(o.createdAt),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: kGreyText,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    o.status.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: statusColor,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    pnl == null
                                        ? '—'
                                        : '${pnl >= 0 ? '+' : ''}\$${pnl.abs().toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: pnlColor,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${_symName(o.symbol)} ${o.side.toUpperCase()} ${formatSizeFor(o.symbol, o.size)}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${o.status == 'pending' ? (o.pendingPrice?.toStringAsFixed(2) ?? '—') : (o.entryPrice?.toStringAsFixed(2) ?? '—')} → ${o.exitPrice?.toStringAsFixed(2) ?? (o.status == 'open' ? 'open' : '---')}',
                                style: TextStyle(
                                  color: kGreyText,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Text(
                                    'S/L: ${o.stopLoss ?? '-'}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    'T/P: ${o.takeProfit ?? '-'}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  const Spacer(),
                                  Text(
                                    'Lev ×${o.leverage} • Commission: \$${o.commission.toStringAsFixed(2)}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ],
                              ),

                              if (o.status == 'open')
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    OutlinedButton(
                                      onPressed: () => _closeOrder(o),
                                      child: const Text('CLOSE'),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      onPressed: () => _editOrder(o),
                                      child: const Text('EDIT'),
                                    ),
                                  ],
                                ),
                              if (o.status == 'pending')
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    OutlinedButton(
                                      onPressed: () => _cancelOrder(o),
                                      child: const Text('CANCEL'),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      onPressed: () => _editOrder(o),
                                      child: const Text('EDIT'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  bool _matchesTime(DateTime? t, DateTime now) {
    switch (_timeFilter) {
      case 'today':
        return t != null &&
            t.year == now.year &&
            t.month == now.month &&
            t.day == now.day;
      case 'week':
        return t != null && !t.isBefore(now.subtract(const Duration(days: 7)));
      case 'month':
        return t != null && !t.isBefore(DateTime(now.year, now.month, 1));
      case 'threemonths':
        return t != null && !t.isBefore(DateTime(now.year, now.month - 2, 1));
      default:
        return true;
    }
  }

  String _symName(String symbol) {
    const map = {
      'XAUUSD': 'GOLD',
      'XAGUSD': 'SILVER',
      'BTCUSD': 'BITCOIN',
      'ETHUSD': 'ETHEREUM',
      'EURUSD': 'EUR/USD',
      'GBPUSD': 'GBP/USD',
      'UKOIL': 'BRENT OIL',
      'USOIL': 'WTI OIL',
      'US30': 'DOW JONES',
    };
    return map[symbol] ?? symbol;
  }

  String _fmtDate(DateTime? dt) {
    if (dt == null) return '—';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String two(int v) => v.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day} ${two(dt.hour)}:${two(dt.minute)}';
  }
}

// ============================================================
// ۳. کلاس‌های دارایی و انتخاب
// ============================================================
class Asset {
  final String symbol;
  final String displayName;
  final String shortName;
  final String imageUrl;
  final String? quoteImageUrl;
  final IconData icon;
  final Color color;

  const Asset({
    required this.symbol,
    required this.displayName,
    required this.shortName,
    required this.imageUrl,
    this.quoteImageUrl,
    required this.icon,
    required this.color,
  });
}

const List<Asset> kAssets = [
  Asset(
    symbol: 'XAUUSD',
    displayName: 'Gold',
    shortName: 'XAU',
    imageUrl: 'https://file.trendofx.com/broker/img/xauusd12.png',
    icon: Icons.monetization_on,
    color: Color(0xFFFFC107),
  ),
  Asset(
    symbol: 'XAGUSD',
    displayName: 'Silver',
    shortName: 'XAG',
    imageUrl: 'https://file.trendofx.com/broker/img/xagusd3.png',
    icon: Icons.circle,
    color: Color(0xFFB0BEC5),
  ),
  Asset(
    symbol: 'US30',
    displayName: 'Dow Jones',
    shortName: 'US30',
    imageUrl: 'https://file.trendofx.com/broker/img/us30.png',
    icon: Icons.trending_up,
    color: Color(0xFF1565C0),
  ),
  Asset(
    symbol: 'BTCUSD',
    displayName: 'Bitcoin',
    shortName: 'BTC',
    imageUrl:
        'https://fa.trendo.com/wp-content/webp-express/webp-images/uploads/2026/06/bitcoin3-1.png.webp',
    icon: Icons.currency_bitcoin,
    color: Color(0xFFF7931A),
  ),
  Asset(
    symbol: 'UKOIL',
    displayName: 'Brent Crude',
    shortName: 'BRENT',
    imageUrl: 'https://file.trendofx.com/broker/img/ukousd.png',
    icon: Icons.local_gas_station,
    color: Color(0xFF2E7D32),
  ),
  Asset(
    symbol: 'USOIL',
    displayName: 'WTI Crude',
    shortName: 'WTI',
    imageUrl: 'https://file.trendofx.com/broker/img/usousd.png',
    icon: Icons.local_gas_station,
    color: Color(0xFF1B5E20),
  ),

  Asset(
    symbol: 'ETHUSD',
    displayName: 'Ethereum',
    shortName: 'ETH',
    imageUrl: 'https://file.trendofx.com/broker/img/ethusd.png',
    icon: Icons.circle,
    color: Color(0xFF627EEA),
  ),
];

class AssetSelection extends ChangeNotifier {
  Asset _asset = kAssets.first;
  Asset get asset => _asset;
  void select(Asset asset) {
    if (asset.symbol == _asset.symbol) return;
    _asset = asset;
    notifyListeners();
  }
}

final AssetSelection selection = AssetSelection();

int pricePrecision(String symbol) => switch (symbol) {
  'EURUSD' || 'GBPUSD' => 5,
  'UKOIL' || 'USOIL' => 3,
  'US30' => 2,
  _ => 2,
};

// مشخصات نمادها (InstrumentSpec، kInstrumentSpecs، instrumentSpecFor،
// decimalsForStep، commissionEstimate و کمک‌کننده‌های حجم) در ماژول مستقل
// lib/instrument_utils.dart قرار دارند تا بدون نیاز به راه‌اندازی Supabase
// قابل تست واحد باشند.

// رنگ‌های تم تیره Trendo — هماهنگ با صفحه پوزیشن
const kBgColor = Color(0xFF131722);
const kCardColor = Color(0xFF1E222D);
const kBorderColor = Color(0xFF2A2E39);
const kTextColor = Colors.white;
const kGreyText = Color(0xFF787B86);

// لوریج ثابت سیستم — همه سفارش‌ها با این لوریج ثبت می‌شوند
const int kDefaultLeverage = 300;

PriceFormat priceFormatFor(String symbol) {
  final p = pricePrecision(symbol);
  return PriceFormat.price(precision: p, minMove: 1 / math.pow(10, p));
}

// ============================================================
// ۴. سرویس Biquote
// ============================================================
class MarketData {
  const MarketData(this.bars, this.volumes);
  final List<CandlestickData> bars;
  final List<double> volumes;
  bool get hasVolume => volumes.any((v) => v > 0);
  static const empty = MarketData([], []);
}

class BiquoteService {
  static const String _baseUrl = 'https://biquote.io/api';

  static Future<MarketData> fetchCandles({
    required String symbol,
    required String interval,
    int limit = 500,
  }) async {
    final url = '$_baseUrl/$symbol/ohlc?interval=$interval&limit=$limit';
    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return MarketData.empty;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final bars = data['bars'] as List<dynamic>? ?? [];
      final byTime = <int, (CandlestickData, double)>{};
      for (final bar in bars) {
        final b = bar as Map<String, dynamic>;
        final t =
            DateTime.parse(b['openTime'] as String).millisecondsSinceEpoch ~/
            1000;
        final v = b['volume'] ?? b['tickVolume'] ?? b['vol'] ?? b['v'];
        byTime[t] = (
          CandlestickData(
            time: t,
            open: (b['open'] as num).toDouble(),
            high: (b['high'] as num).toDouble(),
            low: (b['low'] as num).toDouble(),
            close: (b['close'] as num).toDouble(),
          ),
          v is num ? v.toDouble() : 0.0,
        );
      }
      final times = byTime.keys.toList()..sort();
      return MarketData(
        [for (final t in times) byTime[t]!.$1],
        [for (final t in times) byTime[t]!.$2],
      );
    } catch (e) {
      return MarketData.empty;
    }
  }

  static Future<double?> fetchLatestPrice(String symbol) async {
    try {
      final res = await http
          .get(Uri.parse('$_baseUrl/$symbol'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return (data['mid'] as num?)?.toDouble() ??
          (data['last'] as num?)?.toDouble() ??
          (data['price'] as num?)?.toDouble();
    } catch (e) {
      return null;
    }
  }
}

const List<String> kChartIntervals = [
  '1m',
  '3m',
  '5m',
  '15m',
  '30m',
  '1h',
  '2h',
  '4h',
  '6h',
  '8h',
  '12h',
  '1D',
];

// interval -> seconds lookup (full set)
const Map<String, int> kIntervalSeconds = {
  '1m': 60,
  '3m': 180,
  '5m': 300,
  '15m': 900,
  '30m': 1800,
  '1h': 3600,
  '2h': 7200,
  '4h': 14400,
  '6h': 21600,
  '8h': 28800,
  '12h': 43200,
  '1D': 86400,
};

CandlestickData? mergeTick(
  CandlestickData last,
  double price,
  String interval,
) {
  final lastTime = last.time.toInt();
  final tf = kIntervalSeconds[interval] ?? 0;
  final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
  final steps = tf == 0 ? 0 : math.max(0, (now - lastTime) ~/ tf);
  if (steps == 0) {
    return CandlestickData(
      time: lastTime,
      open: last.open,
      high: math.max(last.high, price),
      low: math.min(last.low, price),
      close: price,
    );
  }
  return CandlestickData(
    time: lastTime + steps * tf,
    open: last.close,
    high: math.max(last.close, price),
    low: math.min(last.close, price),
    close: price,
  );
}

// ============================================================
// ۷. PositionsScreen — Account summary & open/pending orders
// (Trendo-style dark theme)
// ============================================================
class PositionsScreen extends StatefulWidget {
  const PositionsScreen({super.key});
  @override
  State<PositionsScreen> createState() => _PositionsScreenState();
}

class _PositionsScreenState extends State<PositionsScreen> {
  Map<String, dynamic>? _summary;
  String? _summaryError;
  List<OrderModel> _myOrders = [];
  final Map<String, double?> _livePrices = {};
  final Map<String, String> _marketStates = {};
  // آخرین زمان دریافت tick به تفکیک نماد — برای گیت «قیمت تازه»
  final Map<String, DateTime> _lastTickAt = {};
  // اندازه قرارداد (contract_size) هر نماد از جدول instruments — برای محاسبه PnL
  final Map<String, double> _contractSizes = {};
  DateTime? _lastFetch;
  Timer? _timer;
  final BiquoteStreamService _stream = BiquoteStreamService();
  StreamSubscription<Map<String, dynamic>>? _tickSub;
  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _ordersChannel;

  // رنگ‌های تم ترندو
  static const Color bgColor = Color(0xFF131722);
  static const Color cardColor = Color(0xFF1E222D);
  static const Color borderColor = Color(0xFF2A2E39);
  static const Color textColor = Colors.white;
  static const Color greyText = Color(0xFF787B86);
  static const Color green = Color(0xFF26A69A);
  static const Color red = Color(0xFFEF5350);

  int _precisionFor(String symbol) => switch (symbol) {
    'EURUSD' || 'GBPUSD' => 5,
    'UKOIL' || 'USOIL' => 3,
    _ => 2,
  };

  @override
  void initState() {
    super.initState();
    final signedIn = supabase.auth.currentSession != null;
    _authSub = supabase.auth.onAuthStateChange.listen((auth) {
      if (!mounted) return;
      if (auth.session != null) {
        _refresh();
        _connectStream();
        _loadInstruments();
        _setupRealtimeOrders();
      } else {
        setState(() {
          _summary = null;
          _summaryError = null;
          _myOrders = [];
          _contractSizes.clear();
          _livePrices.clear();
          _marketStates.clear();
          _lastTickAt.clear();
        });
      }
    });
    if (signedIn) {
      _refresh().then((_) => _connectStream());
      _loadInstruments();
      _setupRealtimeOrders();
    }
    _timer = Timer.periodic(
      const Duration(seconds: 6),
      (_) => _refreshThrottled(),
    );
  }

  /// بارگذاری اندازه قرارداد نمادها از جدول instruments برای محاسبه PnL
  Future<void> _loadInstruments() async {
    if (supabase.auth.currentUser == null) return;
    try {
      final res = await supabase
          .from('instruments')
          .select('symbol, contract_size');
      if (!mounted) return;
      final Map<String, double> sizes = {};
      for (final row in res as List) {
        final map = row as Map;
        final sym = map['symbol'] as String?;
        final cs = (map['contract_size'] as num?)?.toDouble();
        if (sym != null && cs != null && cs > 0) sizes[sym] = cs;
      }
      setState(() => _contractSizes.addAll(sizes));
    } catch (e) {
      debugPrint('_loadInstruments failed: $e');
    }
  }

  /// اشتراک realtime روی جدول orders کاربر — به‌روزرسانی بلافاصلهٔ UI
  /// پس از هر تغییری که موتور Python در سفارش‌ها ایجاد می‌کند.
  void _setupRealtimeOrders() {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    _ordersChannel?.unsubscribe();
    _ordersChannel = supabase
        .channel('public:orders:${user.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'orders',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: user.id,
          ),
          callback: (payload) {
            if (!mounted) return;
            _loadMyOrders();
            _loadSummary();
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tickSub?.cancel();
    _authSub?.cancel();
    _ordersChannel?.unsubscribe();
    // _stream.dispose(); → حذف شد: سرویس Singleton است و اتصال
    // WebSocket مشترک نباید با dispose شدن یک صفحه قطع شود.
    super.dispose();
  }

  void _refreshThrottled() {
    final now = DateTime.now();
    final last = _lastFetch;
    if (last != null && now.difference(last).inSeconds < 5) return;
    _lastFetch = now;
    _refresh();
  }

  Future<void> _refresh() async {
    if (supabase.auth.currentUser == null) return;
    await Future.wait([_loadSummary(), _loadMyOrders()]);
    // Live prices now come from WebSocket.
  }

  Future<void> _loadSummary({bool retried = false}) async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    try {
      final res = await supabase.rpc('get_account_summary');
      if (!mounted) return;
      final Map<String, dynamic>? row;
      if (res is List) {
        row = res.isEmpty ? null : (res.first as Map).cast<String, dynamic>();
      } else if (res is Map) {
        row = res.cast<String, dynamic>();
      } else {
        row = null;
      }
      if (row != null) {
        setState(() {
          _summary = row;
          _summaryError = null;
        });
      } else {
        await _fallbackSummary(user.id);
      }
    } catch (e) {
      debugPrint('_loadSummary failed: $e');
      if (!retried) {
        await Future.delayed(const Duration(milliseconds: 700));
        await _loadSummary(retried: true);
      } else {
        await _fallbackSummary(user.id);
        if (mounted) {
          setState(
            () => _summaryError =
                'Summary unavailable — showing cached server data: $e',
          );
        }
      }
    }
  }

  /// Safety net: اگر get_account_summary در دسترس نباشد، مقادیر کش‌شدهٔ
  /// موتور را از ردیف profile می‌خوانیم. هیچ محاسبهٔ client-side انجام
  /// نمی‌شود — PnL/balance/margin مرجع موتور Python هستند.
  Future<void> _fallbackSummary(String userId) async {
    try {
      final prof = await supabase
          .from('profiles')
          .select(
            'balance, liquidated, equity, used_margin, free_margin, '
            'margin_level',
          )
          .eq('id', userId)
          .single();
      if (!mounted) return;
      setState(
        () => _summary = {
          'balance': prof['balance'],
          'equity': prof['equity'],
          'used_margin': prof['used_margin'],
          'free_margin': prof['free_margin'],
          'margin_level': prof['margin_level'],
          'liquidated': prof['liquidated'] == true,
        },
      );
    } catch (e) {
      debugPrint('_fallbackSummary failed: $e');
      if (!mounted) return;
      setState(
        () => _summary = {
          'balance': null,
          'equity': null,
          'used_margin': null,
          'free_margin': null,
          'margin_level': null,
          'floating_pnl': null,
          'liquidated': false,
        },
      );
    }
  }

  Future<void> _loadMyOrders({bool retried = false}) async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    try {
      final res = await supabase.rpc('get_orders', params: {'p_status': null});
      if (mounted) {
        setState(() {
          _myOrders = (res as List).map((e) => OrderModel.fromJson(e)).toList();
        });
        // Subscribe to new open symbols
        if (_tickSub != null) {
          final syms = _myOrders
              .where((o) => o.status == 'open')
              .map((o) => o.symbol)
              .toSet()
              .toList();
          if (syms.isNotEmpty) _stream.subscribe(syms);
        }
      }
    } catch (e) {
      debugPrint('_loadMyOrders failed: $e');
      if (!retried) {
        await Future.delayed(const Duration(milliseconds: 700));
        await _loadMyOrders(retried: true);
      }
    }
  }

  Future<void> _connectStream() async {
    if (supabase.auth.currentUser == null) return;
    try {
      _tickSub?.cancel();
      _tickSub = _stream.tickStream.listen((tick) {
        final symbol = tick['symbol'] as String?;
        if (symbol == null) return;
        final state = tick['marketState'] as String?;
        if (state != null) {
          _marketStates[symbol] = state;
        } else if (tick['stale'] == true) {
          _marketStates[symbol] = 'closed';
        }
        final mid =
            (tick['mid'] as num?)?.toDouble() ??
            (((tick['bid'] as num?)?.toDouble() ?? 0) +
                    ((tick['ask'] as num?)?.toDouble() ?? 0)) /
                2;
        if (mid > 0) {
          _lastTickAt[symbol] = DateTime.now();
          if (mounted) {
            setState(() => _livePrices[symbol] = mid);
          }
        }
      });
      await _stream.connect();
      final symbols = _myOrders
          .where((o) => o.status == 'open')
          .map((o) => o.symbol)
          .toSet()
          .toList();
      if (symbols.isNotEmpty) await _stream.subscribe(symbols);
    } catch (e) {
      debugPrint('Positions stream failed: $e');
    }
  }

  // PnL نمایشی صرفاً از سمت سرور (ردیف profile یا سفارش) می‌آید؛
  // هیچ محاسبهٔ client-side نباید وجود داشته باشد.

  static const Duration _maxTickAge = Duration(seconds: 5);

  /// قیمت تنها زمانی «زنده» محسوب می‌شود که اخیراً tick دریافت شده باشد.
  bool _isFresh(String symbol) {
    final t = _lastTickAt[symbol];
    return t != null && DateTime.now().difference(t) < _maxTickAge;
  }

  bool _canTrade(String symbol) =>
      _marketStates[symbol] != 'closed' && _isFresh(symbol);

  String _fmtNum(double? v) => v == null ? '0.00' : v.toStringAsFixed(2);

  String _fmtDateTime(DateTime? dt) {
    if (dt == null) return '—';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String two(int v) => v.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day} ${two(dt.hour)}:${two(dt.minute)}';
  }

  String _symbolDisplayName(String symbol) {
    const map = {
      'XAUUSD': 'GOLD',
      'XAGUSD': 'SILVER',
      'BTCUSD': 'BITCOIN',
      'ETHUSD': 'ETHEREUM',
      'EURUSD': 'EUR/USD',
      'GBPUSD': 'GBP/USD',
      'UKOIL': 'BRENT OIL',
      'USOIL': 'WTI OIL',
      'US30': 'DOW JONES',
    };
    return map[symbol] ?? symbol;
  }

  Future<void> _closeAllPositions() async {
    if (_summary?['liquidated'] == true) {
      showTopToast(context, 'Account is liquidated. Trading is disabled.');
      return;
    }
    final openOrders = _myOrders.where((o) => o.status == 'open').toList();
    final closedSymbols = openOrders
        .where((o) => !_canTrade(o.symbol))
        .map((o) => o.symbol)
        .toSet();
    if (closedSymbols.isNotEmpty) {
      showTopToast(
        context,
        'Cannot close ${closedSymbols.join(', ')} — market(s) closed',
        info: true,
      );
      return;
    }
    final openCount = openOrders.length;
    if (openCount == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardColor,
        title: const Text(
          'Close all positions',
          style: TextStyle(color: textColor),
        ),
        content: Text(
          'Close $openCount open position(s)? Each will be sent to the engine.',
          style: const TextStyle(color: textColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: greyText)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: red),
            child: const Text('Close All'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // فقط درخواست بستن دستی برای هر پوزیشن open ارسال می‌شود؛
    // موتور Python واقعاً می‌بندد. هیچ منطق اجرایی در Flutter نیست.
    for (final o in openOrders) {
      try {
        await supabase.rpc('close_order', params: {'p_order_id': o.id});
      } catch (e) {
        if (mounted) showTopToast(context, 'Error closing ${o.symbol}: $e');
      }
    }
    await _refresh();
    if (mounted) {
      showTopToast(context, 'Close requests sent to engine', ok: true);
    }
  }

  Future<void> _closeMyPosition(OrderModel order) async {
    if (_summary?['liquidated'] == true) {
      showTopToast(context, 'Account is liquidated. Trading is disabled.');
      return;
    }
    if (!_canTrade(order.symbol)) {
      showTopToast(context, 'Market is closed for ${order.symbol}', info: true);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardColor,
        title: Text(
          'Close ${order.symbol}',
          style: const TextStyle(color: textColor),
        ),
        content: const Text(
          'Close at current market price (server-side).',
          style: TextStyle(color: textColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: greyText)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: red),
            child: const Text('Close Order'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await supabase.rpc('close_order', params: {'p_order_id': order.id});
      if (mounted) {
        showTopToast(context, 'Close request sent to engine', ok: true);
      }
      await _refresh();
    } catch (e) {
      if (mounted) {
        showTopToast(context, orderErrorMessage(e));
      }
    }
  }

  Future<void> _cancelMyOrder(OrderModel order) async {
    try {
      await supabase.rpc('cancel_order', params: {'p_id': order.id});
      await _refresh();
    } catch (e) {
      if (mounted) {
        showTopToast(context, orderErrorMessage(e));
      }
    }
  }

  Future<void> _editMyOrder(OrderModel order) async {
    final precision = _precisionFor(order.symbol);
    final tpCtrl = TextEditingController(
      text: order.takeProfit != null
          ? order.takeProfit!.toStringAsFixed(precision)
          : '0.00',
    );
    final slCtrl = TextEditingController(
      text: order.stopLoss != null
          ? order.stopLoss!.toStringAsFixed(precision)
          : '0.00',
    );

    // رنگ‌های تم ترندو
    const bgColor = Color(0xFF131722);
    const panelColor = Color(0xFF1E222D);
    const textColor = Colors.white;
    const greyText = Color(0xFF787B86);
    const borderColor = Color(0xFF2A2E39);
    const green = Color(0xFF26A69A);
    const red = Color(0xFFEF5350);

    // استپر عددی: هر بار کلیک، 1 واحد به مقدار فعلی اضافه/کم می‌کند
    Widget numRow(TextEditingController ctrl) {
      const double step = 1.0; // گام یک واحد کامل
      return Container(
        decoration: BoxDecoration(
          color: panelColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.remove, size: 18, color: textColor),
              onPressed: () {
                var v = double.tryParse(ctrl.text) ?? 0;
                v -= step;
                if (v < 0) v = 0;
                ctrl.text = v.toStringAsFixed(precision);
              },
            ),
            Expanded(
              child: TextField(
                controller: ctrl,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: const [
                  NumericTextFormatter(allowDecimal: true),
                ],
                style: const TextStyle(
                  color: textColor,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add, size: 18, color: textColor),
              onPressed: () {
                var v = double.tryParse(ctrl.text) ?? 0;
                v += step;
                ctrl.text = v.toStringAsFixed(precision);
              },
            ),
          ],
        ),
      );
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Container(
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // هدر رنگی
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: order.side == 'buy' ? green : red,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(11),
                  ),
                ),
                child: Text(
                  '${_symbolDisplayName(order.symbol)} ${order.side.toUpperCase()}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              // بدنه
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _infoRow(
                      'Size',
                      formatSizeFor(order.symbol, order.size),
                      textColor,
                    ),
                    _infoRow('ID', order.id.substring(0, 8), textColor),
                    _infoRow(
                      'Opened at',
                      order.entryPrice?.toStringAsFixed(precision) ?? '—',
                      textColor,
                    ),
                    _infoRow(
                      'On date',
                      _fmtDateTime(order.createdAt),
                      textColor,
                    ),
                    const SizedBox(height: 8),
                    const Divider(height: 1, color: borderColor),
                    const SizedBox(height: 8),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6, top: 4),
                      child: Text(
                        'Take profit',
                        style: TextStyle(
                          fontSize: 12,
                          color: greyText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    numRow(tpCtrl),
                    const SizedBox(height: 12),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6, top: 4),
                      child: Text(
                        'Stop loss',
                        style: TextStyle(
                          fontSize: 12,
                          color: greyText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    numRow(slCtrl),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: order.side == 'buy' ? green : red,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text(
                          'Submit',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (saved != true || !mounted) return;
    final tp = tpCtrl.text.isEmpty ? null : double.tryParse(tpCtrl.text);
    final sl = slCtrl.text.isEmpty ? null : double.tryParse(slCtrl.text);

    try {
      await supabase.rpc(
        'edit_order',
        params: {
          'p_order_id': order.id,
          'p_take_profit': tp,
          'p_stop_loss': sl,
        },
      );
      await _refresh();
    } catch (e) {
      if (mounted) {
        showTopToast(context, orderErrorMessage(e));
      }
    }
  }

  // ویجت کمکی برای نمایش ردیف‌های اطلاعات ثابت
  Widget _infoRow(String label, String value, Color textColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: Color(0xFF787B86)),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _positionCard(OrderModel o) {
    final precision = _precisionFor(o.symbol);
    final isOpen = o.status == 'open';
    final isPending = o.status == 'pending';
    // برای سفارش‌های pending که entry_price/A 0 است، pending_price نمایش داده
    // می‌شود؛ در غیر این صورت entry_price (مقدار واقعی ذخیره‌شده).
    final displayPrice = isPending
        ? (o.pendingPrice?.toStringAsFixed(precision) ?? '—')
        : (o.entryPrice?.toStringAsFixed(precision) ?? '—');
    // PnL هر کارت فقط از داده همان سفارش خوانده می‌شود؛ floating_pnl حساب
    // تجمیعی است و نباید به هر موقعیت نسبت داده شود.
    final last = _livePrices[o.symbol];
    // PnL لحظه‌ای نمایشی — فقط برای پوزیشن‌های باز که قیمت زنده و
    // contract_size معلوم دارند؛ مرجع قطعی همچنان سمت موتور/Supabase است.
    // اگر در دسترس نبود، همان pnl ذخیره‌شدهٔ سفارش نمایش داده می‌شود
    // (برای open معمولاً null → «—»).
    final contractSize = _contractSizes[o.symbol];
    final livePnl =
        (isOpen && o.entryPrice != null && last != null && contractSize != null)
        ? livePnlEstimate(
            entryPrice: o.entryPrice!,
            currentPrice: last,
            size: o.size,
            contractSize: contractSize,
            isBuy: o.side == 'buy',
          )
        : null;
    final pnlDisplay = livePnl ?? o.pnl;
    final pnlDisplayUp = pnlDisplay != null && pnlDisplay >= 0;
    final pnlDisplayColor = pnlDisplayUp ? green : red;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: o.side == 'buy'
                      ? green.withValues(alpha: 0.15)
                      : red.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  o.side.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: o.side == 'buy' ? green : red,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_symbolDisplayName(o.symbol)} ${formatSizeFor(o.symbol, o.size)}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              const Spacer(),
              Text(
                pnlDisplay == null
                    ? '—'
                    : '${pnlDisplayUp ? '+' : ''}\$${pnlDisplay.abs().toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: pnlDisplayColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                displayPrice,
                style: const TextStyle(fontSize: 12, color: textColor),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Icon(Icons.arrow_forward, size: 12, color: greyText),
              ),
              if (isOpen)
                Text(
                  last == null ? '—' : last.toStringAsFixed(precision),
                  style: const TextStyle(fontSize: 12, color: textColor),
                )
              else
                Text(
                  o.exitPrice?.toStringAsFixed(precision) ?? '—',
                  style: const TextStyle(fontSize: 12, color: textColor),
                ),
              const Spacer(),
              if (o.stopLoss != null)
                Text(
                  'S/L ${o.stopLoss!.toStringAsFixed(precision)}',
                  style: const TextStyle(fontSize: 11, color: greyText),
                ),
              if (o.takeProfit != null) ...[
                const SizedBox(width: 8),
                Text(
                  'T/P ${o.takeProfit!.toStringAsFixed(precision)}',
                  style: const TextStyle(fontSize: 11, color: greyText),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Commission: \$${o.commission.toStringAsFixed(2)} • Margin: '
            '\$${o.margin.toStringAsFixed(2)}',
            style: const TextStyle(fontSize: 11, color: greyText),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: borderColor),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                _fmtDateTime(o.createdAt),
                style: const TextStyle(fontSize: 11, color: greyText),
              ),
              const Spacer(),
              if (isOpen) ...[
                if (_canTrade(o.symbol))
                  _actionBtn('CLOSE', red, () => _closeMyPosition(o))
                else
                  _actionBtn('MARKET CLOSED', greyText, () {}),
                const SizedBox(width: 8),
                _actionBtn('EDIT', greyText, () => _editMyOrder(o)),
              ] else ...[
                _actionBtn('CANCEL', red, () => _cancelMyOrder(o)),
                const SizedBox(width: 8),
                _actionBtn('EDIT', greyText, () => _editMyOrder(o)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionBtn(String label, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: color.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final balance = (s?['balance'] as num?)?.toDouble();
    final equity = (s?['equity'] as num?)?.toDouble();
    final used = (s?['used_margin'] as num?)?.toDouble();
    final free = (s?['free_margin'] as num?)?.toDouble();
    final level = (s?['margin_level'] as num?)?.toDouble();
    final openOrders = _myOrders.where((o) => o.status == 'open').toList();
    final pendingOrders = _myOrders
        .where((o) => o.status == 'pending')
        .toList();

    Widget statRow(
      String label,
      String value, {
      bool bold = false,
      Color? valueColor,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5, color: greyText)),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? textColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: const Text(
          'Account',
          style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: textColor),
            onPressed: _refresh,
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          color: green,
          backgroundColor: cardColor,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // کارت خلاصه حساب
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  children: [
                    statRow('Balance', '\$${_fmtNum(balance)}'),
                    statRow(
                      'Equity',
                      '\$${_fmtNum(equity)}',
                      bold: true,
                      valueColor: green,
                    ),
                    statRow('Margin', '\$${_fmtNum(used)}'),
                    statRow('Free margin', '\$${_fmtNum(free)}'),
                    statRow(
                      'Margin level',
                      level == null ? '—' : '${level.toStringAsFixed(2)}',
                    ),
                    if (_summaryError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _summaryError!,
                          style: const TextStyle(color: red, fontSize: 11),
                        ),
                      ),
                    if (s?['liquidated'] == true)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: red.withValues(alpha: 0.6)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: red,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Account liquidated: all positions were closed '
                                'and balance is \$0. Trading is disabled.',
                                style: TextStyle(
                                  color: red,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // هدر سفارشات
              Row(
                children: [
                  const Text(
                    'Positions',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: openOrders.isEmpty ? null : _closeAllPositions,
                    icon: const Icon(Icons.close, size: 16, color: red),
                    label: const Text(
                      'Close all',
                      style: TextStyle(fontSize: 12, color: red),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              if (_myOrders.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: Text(
                      'No open positions',
                      style: TextStyle(fontSize: 13, color: greyText),
                    ),
                  ),
                )
              else ...[
                for (final o in openOrders) _positionCard(o),
                for (final o in pendingOrders) _positionCard(o),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
