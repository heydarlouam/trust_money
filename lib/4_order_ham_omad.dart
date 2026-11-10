import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:swm_chart/swm_chart.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:swm_chart/swm_chart.dart';

class OrderModel {
  final String id;
  final String userId;
  final String symbol;
  final String side;
  final String orderType;
  final double size;
  final double entryPrice;
  final double? exitPrice;
  final double? takeProfit;
  final double? stopLoss;
  final String status;
  final double? pnl;
  final DateTime createdAt;

  OrderModel({
    required this.id,
    required this.userId,
    required this.symbol,
    required this.side,
    required this.orderType,
    required this.size,
    required this.entryPrice,
    this.exitPrice,
    this.takeProfit,
    this.stopLoss,
    required this.status,
    this.pnl,
    required this.createdAt,
  });

  factory OrderModel.fromJson(Map<String, dynamic> json) {
    return OrderModel(
      id: json['id'],
      userId: json['user_id'],
      symbol: json['symbol'],
      side: json['side'],
      orderType: json['order_type'] ?? 'market',
      size: (json['size'] as num).toDouble(),
      entryPrice: (json['entry_price'] as num).toDouble(),
      exitPrice: (json['exit_price'] as num?)?.toDouble(),
      takeProfit: (json['take_profit'] as num?)?.toDouble(),
      stopLoss: (json['stop_loss'] as num?)?.toDouble(),
      status: json['status'],
      pnl: (json['pnl'] as num?)?.toDouble(),
      createdAt: DateTime.parse(json['created_at']),
    );
  }
}

// ============================================================
// ۱. مقداردهی اولیه Supabase
// ============================================================
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: 'https://qbnwvshmbulwznxifmpe.supabase.co',
    anonKey: 'sb_publishable_77kaIpI7ern3_Nir1u8k1g_M7T6kmUo',
  );
  runApp(const MyApp());
}

final supabase = Supabase.instance.client;

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<OrderModel> _orders = [];
  bool _loading = true;
  String _filter = 'all';
  RealtimeChannel? _realtimeChannel;

  @override
  void initState() {
    super.initState();
    _loadOrders();
    _setupRealtime();
  }

  @override
  void dispose() {
    _realtimeChannel?.unsubscribe();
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
            // هر بار تغییری در سفارشات رخ داد، لیست را دوباره بارگیری کن
            _loadOrders();
          },
        )
        .subscribe();
  }

  Future<void> _loadOrders() async {
    setState(() => _loading = true);
    try {
      final res = await supabase.rpc(
        'get_orders',
        params: {'p_status': _filter == 'all' ? null : _filter},
      );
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
    final priceCtrl = TextEditingController(text: order.entryPrice.toString());
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Close ${order.symbol}'),
        content: TextField(
          controller: priceCtrl,
          decoration: const InputDecoration(labelText: 'Exit Price'),
          keyboardType: TextInputType.number,
        ),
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
        await supabase.rpc(
          'close_order',
          params: {'p_id': order.id, 'p_exit': double.parse(priceCtrl.text)},
        );
        _loadOrders();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  Future<void> _editOrder(OrderModel order) async {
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
            ),
            const SizedBox(height: 8),
            TextField(
              controller: slCtrl,
              decoration: const InputDecoration(labelText: 'Stop Loss'),
              keyboardType: TextInputType.number,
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
        await supabase.rpc(
          'edit_order',
          params: {
            'p_id': order.id,
            'p_tp': tpCtrl.text.isEmpty ? null : double.parse(tpCtrl.text),
            'p_sl': slCtrl.text.isEmpty ? null : double.parse(slCtrl.text),
          },
        );
        _loadOrders();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: Column(
        children: [
          // فیلترها
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: _filter == 'all',
                  onSelected: (v) {
                    if (v) {
                      setState(() => _filter = 'all');
                      _loadOrders();
                    }
                  },
                ),
                ChoiceChip(
                  label: const Text('Open'),
                  selected: _filter == 'open',
                  onSelected: (v) {
                    if (v) {
                      setState(() => _filter = 'open');
                      _loadOrders();
                    }
                  },
                ),
                ChoiceChip(
                  label: const Text('Closed'),
                  selected: _filter == 'closed',
                  onSelected: (v) {
                    if (v) {
                      setState(() => _filter = 'closed');
                      _loadOrders();
                    }
                  },
                ),
              ],
            ),
          ),
          // لیست سفارشات
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _orders.isEmpty
                ? const Center(child: Text('No orders found'))
                : ListView.builder(
                    itemCount: _orders.length,
                    itemBuilder: (ctx, i) {
                      final o = _orders[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: ListTile(
                          title: Text(
                            '${o.side.toUpperCase()} ${o.size} ${o.symbol}',
                          ),
                          subtitle: Text(
                            'Entry: \$${o.entryPrice} | ${o.status.toUpperCase()}',
                          ),
                          trailing: o.status == 'open'
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.edit,
                                        color: Colors.blue,
                                      ),
                                      onPressed: () => _editOrder(o),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.close,
                                        color: Colors.red,
                                      ),
                                      onPressed: () => _closeOrder(o),
                                    ),
                                  ],
                                )
                              : Text(
                                  o.pnl != null
                                      ? '\$${o.pnl!.toStringAsFixed(2)}'
                                      : '',
                                  style: TextStyle(
                                    color: (o.pnl ?? 0) >= 0
                                        ? Colors.green
                                        : Colors.red,
                                    fontWeight: FontWeight.bold,
                                  ),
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
}

// ============================================================
// ۳. کلاس‌های دارایی و انتخاب
// ============================================================
class Asset {
  final String symbol;
  final String displayName;
  final String shortName;
  final IconData icon;
  final Color color;

  const Asset({
    required this.symbol,
    required this.displayName,
    required this.shortName,
    required this.icon,
    required this.color,
  });
}

const List<Asset> kAssets = [
  Asset(
    symbol: 'XAUUSD',
    displayName: 'طلا',
    shortName: 'XAU',
    icon: Icons.monetization_on,
    color: Color(0xFFFFC107),
  ),
  Asset(
    symbol: 'XAGUSD',
    displayName: 'نقره',
    shortName: 'XAG',
    icon: Icons.circle,
    color: Color(0xFFB0BEC5),
  ),
  Asset(
    symbol: 'BTCUSD',
    displayName: 'بیت‌کوین',
    shortName: 'BTC',
    icon: Icons.currency_bitcoin,
    color: Color(0xFFF7931A),
  ),
  Asset(
    symbol: 'ETHUSD',
    displayName: 'اتریوم',
    shortName: 'ETH',
    icon: Icons.diamond,
    color: Color(0xFF627EEA),
  ),
  Asset(
    symbol: 'EURUSD',
    displayName: 'یورو / دلار',
    shortName: 'EUR',
    icon: Icons.euro,
    color: Color(0xFF1976D2),
  ),
  Asset(
    symbol: 'GBPUSD',
    displayName: 'پوند / دلار',
    shortName: 'GBP',
    icon: Icons.currency_pound,
    color: Color(0xFF388E3C),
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
  _ => 2,
};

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

const Map<String, int> kIntervalSeconds = {
  '1m': 60,
  '5m': 300,
  '15m': 900,
  '30m': 1800,
  '1h': 3600,
  '4h': 14400,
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
// ۵. اپ اصلی و HomeScreen
// ============================================================
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Trust Money',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.red,
          primary: Colors.red.shade700,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: AppBarTheme(
          backgroundColor: Colors.red.shade700,
          foregroundColor: Colors.white,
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
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.red.shade700, width: 2),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: const [
          TradingScreen(),
          ProScreen(),
          WatchlistScreen(),
          HistoryScreen(),
          AuthGate(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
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
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

// ============================================================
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
// ۸. ProfilePage (نمایش و ویرایش پروفایل)
// ============================================================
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

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameController.dispose();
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
            : ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (_error != null) ...[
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
                              _error!,
                              style: TextStyle(color: Colors.red.shade900),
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
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.green.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.check_circle,
                            color: Colors.green.shade700,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _successMessage!,
                              style: TextStyle(color: Colors.green.shade900),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Center(
                    child: CircleAvatar(
                      radius: 48,
                      backgroundColor: Colors.red.shade100,
                      child: Text(
                        _initials(_profile?['full_name']),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: Colors.red.shade700,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Text(
                      user?.email ?? '',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.person_outline,
                                color: Colors.red.shade700,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Full Name',
                                style: theme.textTheme.titleMedium,
                              ),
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
                          const SizedBox(height: 8),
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
                                                (_profile?['full_name']
                                                    as String?) ??
                                                '';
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
                              (_profile?['full_name'] as String?)?.isNotEmpty ==
                                      true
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
                      leading: Icon(
                        Icons.account_balance_wallet,
                        color: Colors.red.shade700,
                      ),
                      title: const Text('Balance'),
                      trailing: Text(
                        _formatBalance(_profile?['balance']),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Colors.red.shade700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.badge_outlined,
                        color: Colors.red.shade700,
                      ),
                      title: const Text('Role'),
                      trailing: Chip(
                        label: Text(
                          ((_profile?['role'] as String?) ?? 'user')
                              .toUpperCase(),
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
                  const SizedBox(height: 32),
                  OutlinedButton.icon(
                    onPressed: _signOut,
                    icon: const Icon(Icons.logout),
                    label: const Text('Sign Out'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      foregroundColor: Colors.red.shade700,
                      side: BorderSide(color: Colors.red.shade700),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  String _initials(dynamic fullName) {
    if (fullName == null || (fullName as String).trim().isEmpty) return '?';
    final parts = fullName.trim().split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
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
        return Colors.red.shade200;
      case 'deputy':
        return Colors.orange.shade200;
      default:
        return Colors.blue.shade100;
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
  String _userRole = 'user';
  static const _up = Color(0xFF26A69A);
  static const _down = Color(0xFFEF5350);
  static const _intervalLabel = '5m';

  late final ChartController _chart;
  late SeriesApi _main;
  late final LineSeriesApi _sma;
  late final HistogramSeriesApi _volume;
  late final LineSeriesApi _rsi;
  late SeriesMarkersPlugin _markers;

  final List<CandlestickData> _bars = [];
  final List<HistogramData> _volumes = [];
  Timer? _timer;
  bool _loading = true;
  int _loadId = 0;
  bool _loadingHistory = false;
  bool _noMoreHistory = false;
  MainType _type = MainType.candles;
  PriceScaleMode _mode = PriceScaleMode.normal;
  bool? _dark;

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
    _sma = _chart.addLineSeries(
      const LineSeriesOptions(
        color: Color(0xFFFF9800),
        lineWidth: 1,
        lastValueVisible: false,
        priceLineVisible: false,
        crosshairMarkerVisible: false,
        title: 'SMA 20',
      ),
    );
    _volume = _chart.addHistogramSeries(
      const HistogramSeriesOptions(
        priceScaleId: 'volume',
        priceFormat: PriceFormat.volume(),
        lastValueVisible: false,
        priceLineVisible: false,
      ),
    );
    _chart
        .priceScale('volume')
        .applyOptions(
          const PriceScaleOptions(
            scaleMargins: ScaleMargins(top: 0.8, bottom: 0),
          ),
        );
    _rsi = _chart.addLineSeries(
      LineSeriesOptions(
        color: const Color(0xFF7E57C2),
        lineWidth: 1.5,
        priceLineVisible: false,
        title: 'RSI 14',
        autoscaleInfoProvider: (_) =>
            const AutoscaleInfo(priceRange: PriceRange(0, 100)),
      ),
      1,
    );
    _chart.panes()[0].setStretchFactor(3);
    _rsi.createPriceLine(
      const PriceLineOptions(
        price: 70,
        color: Color(0x99EF5350),
        lineStyle: LineStyle.dashed,
      ),
    );
    _rsi.createPriceLine(
      const PriceLineOptions(
        price: 30,
        color: Color(0x9926A69A),
        lineStyle: LineStyle.dashed,
      ),
    );
    _chart
        .priceScale('right', 1)
        .applyOptions(
          const PriceScaleOptions(
            scaleMargins: ScaleMargins(top: 0.1, bottom: 0.1),
          ),
        );
    _chart.subscribeCrosshairMove(_onCrosshairMove);
    _chart.timeScale().subscribeVisibleLogicalRangeChange(_onRangeChange);
    selection.addListener(_onAssetChanged);
    _loadUserRole();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _onTick());
  }

  Future<void> _loadUserRole() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    final data = await supabase
        .from('profiles')
        .select('role')
        .eq('id', user.id)
        .single();
    if (mounted) {
      setState(() => _userRole = data['role']);
    }
  }

  Future<void> _placeOrder(
    String side, {
    double? size,
    double? tp,
    double? sl,
  }) async {
    if (_bars.isEmpty) return;
    final price = _bars.last.close;
    try {
      await supabase.rpc(
        'place_order',
        params: {
          'p_symbol': selection.asset.symbol,
          'p_side': side,
          'p_size': size ?? 1.0,
          'p_price': price,
          'p_take_profit': tp,
          'p_stop_loss': sl,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Order placed successfully'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showOrderDialog(String side) {
    final sizeCtrl = TextEditingController(text: '1.00');
    final tpCtrl = TextEditingController();
    final slCtrl = TextEditingController();
    String orderType = 'market';
    double currentPrice = _bars.isNotEmpty ? _bars.last.close : 0.0;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Row(
              children: [
                CircleAvatar(
                  backgroundColor: side == 'buy' ? Colors.green : Colors.red,
                  child: Icon(
                    side == 'buy' ? Icons.arrow_upward : Icons.arrow_downward,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
                const SizedBox(width: 8),
                Text('${side.toUpperCase()} ${selection.asset.symbol}'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        'Size:',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () {
                          final val = double.tryParse(sizeCtrl.text) ?? 1.0;
                          if (val > 0.01) {
                            sizeCtrl.text = (val - 0.01).toStringAsFixed(2);
                          }
                        },
                      ),
                      SizedBox(
                        width: 60,
                        child: TextField(
                          controller: sizeCtrl,
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: () {
                          final val = double.tryParse(sizeCtrl.text) ?? 1.0;
                          sizeCtrl.text = (val + 0.01).toStringAsFixed(2);
                        },
                      ),
                    ],
                  ),
                  const Divider(),
                  DropdownButtonFormField<String>(
                    value: orderType,
                    decoration: const InputDecoration(
                      labelText: 'Order Type',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'market',
                        child: Text('Market execution'),
                      ),
                      DropdownMenuItem(
                        value: 'limit',
                        child: Text('Limit order'),
                      ),
                      DropdownMenuItem(
                        value: 'stop',
                        child: Text('Stop order'),
                      ),
                    ],
                    onChanged: (v) => setState(() => orderType = v!),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: tpCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Take Profit',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: slCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Stop Loss',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Current Price: \$${currentPrice.toStringAsFixed(2)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: side == 'buy' ? Colors.green : Colors.red,
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  _placeOrder(
                    side,
                    size: double.tryParse(sizeCtrl.text),
                    tp: tpCtrl.text.isEmpty
                        ? null
                        : double.tryParse(tpCtrl.text),
                    sl: slCtrl.text.isEmpty
                        ? null
                        : double.tryParse(slCtrl.text),
                  );
                },
                child: Text('Confirm ${side.toUpperCase()}'),
              ),
            ],
          );
        },
      ),
    );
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
    _markers = createSeriesMarkers(api);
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

  HistogramData _volumeFor(CandlestickData bar, double value) => HistogramData(
    time: bar.time,
    value: value,
    color: (bar.isUp ? _up : _down).withValues(alpha: 0.5),
  );

  List<double> get _closes => _bars.map((b) => b.close).toList();

  void _pushAll() {
    _setMainData();
    _volume.setData(_volumes);
    _pushIndicators();
    if (_type == MainType.baseline && _bars.isNotEmpty) {
      final o = (_main as BaselineSeriesApi).options;
      (_main as BaselineSeriesApi).applyOptions(
        o.copyWith(baseValue: _bars[_bars.length ~/ 2].close),
      );
    }
  }

  void _pushIndicators() {
    final closes = _closes;
    final s = sma(closes, 20);
    final r = rsi(closes);
    _sma.setData([
      for (var i = 0; i < _bars.length; i++)
        if (s[i] != null) LineData(time: _bars[i].time, value: s[i]!),
    ]);
    _rsi.setData([
      for (var i = 0; i < _bars.length; i++)
        if (r[i] != null) LineData(time: _bars[i].time, value: r[i]!),
    ]);
    _markers.setMarkers(_rsiMarkers(r));
  }

  List<SeriesMarker> _rsiMarkers(List<double?> r) {
    final markers = <SeriesMarker>[];
    for (var i = 1; i < r.length; i++) {
      final prev = r[i - 1], cur = r[i];
      if (prev == null || cur == null) continue;
      if (prev < 30 && cur >= 30) {
        markers.add(
          SeriesMarker(
            time: _bars[i].time,
            position: SeriesMarkerPosition.belowBar,
            shape: SeriesMarkerShape.arrowUp,
            color: _up,
            text: 'Buy',
          ),
        );
      } else if (prev > 70 && cur <= 70) {
        markers.add(
          SeriesMarker(
            time: _bars[i].time,
            position: SeriesMarkerPosition.aboveBar,
            shape: SeriesMarkerShape.arrowDown,
            color: _down,
            text: 'Sell',
          ),
        );
      }
    }
    return markers;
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
    _volumes
      ..clear()
      ..addAll([
        for (var i = 0; i < data.bars.length; i++)
          _volumeFor(data.bars[i], data.volumes[i]),
      ]);
    _noMoreHistory = false;
    _pushAll();
    _chart.timeScale().scrollToRealTime();
    setState(() => _loading = false);
  }

  void _onAssetChanged() {
    _markers.detach();
    _chart.removeSeries(_main);
    _main = _createMain(_type);
    _bars.clear();
    _volumes.clear();
    _sma.setData(const []);
    _volume.setData(const []);
    _rsi.setData(const []);
    _hoveredTime = null;
    _load();
  }

  Future<void> _onTick() async {
    if (_loading || _bars.isEmpty) return;
    final symbol = selection.asset.symbol;
    final price = await BiquoteService.fetchLatestPrice(symbol);
    if (price == null ||
        !mounted ||
        _loading ||
        _bars.isEmpty ||
        symbol != selection.asset.symbol)
      return;
    final last = _bars.last;
    final bar = mergeTick(last, price, _intervalLabel);
    if (bar == null) return;
    final newBar = bar.time != last.time;
    final HistogramData vol;
    if (newBar) {
      vol = _volumeFor(bar, 0);
      _bars.add(bar);
      _volumes.add(vol);
    } else {
      vol = _volumeFor(bar, _volumes.last.value);
      _bars[_bars.length - 1] = bar;
      _volumes[_volumes.length - 1] = vol;
    }
    _updateMain(bar);
    _volume.update(vol);
    final closes = _closes;
    final s = sma(closes, 20).last;
    final r = rsi(closes);
    if (s != null) _sma.update(LineData(time: bar.time, value: s));
    if (r.last != null) _rsi.update(LineData(time: bar.time, value: r.last!));
    if (newBar) _markers.setMarkers(_rsiMarkers(r));
    if (_hoveredTime == null) setState(() {});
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
      _volumes.insertAll(0, [
        for (final i in older) _volumeFor(data.bars[i], data.volumes[i]),
      ]);
      _pushAll();
    });
  }

  void _onCrosshairMove(ChartEventParams p) =>
      setState(() => _hoveredTime = p.time);

  void _switchType(MainType type) {
    if (type == _type) return;
    _markers.detach();
    _chart.removeSeries(_main);
    setState(() => _type = type);
    _main = _createMain(type);
    _pushAll();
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
    _chart.dispose();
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
    final vol = hasBars ? _volumes[i] : null;
    final rsiValue = bar == null
        ? null
        : _rsi
              .data()
              .whereType<LineData>()
              .where((d) => d.time == bar.time)
              .firstOrNull
              ?.value;
    final color = (bar?.isUp ?? true) ? _up : _down;
    final dark = _dark ?? false;
    final precision = pricePrecision(selection.asset.symbol);

    return Scaffold(
      appBar: AppBar(
        title: Text('${selection.asset.symbol} · $_intervalLabel'),
        actions: [
          PopupMenuButton<MainType>(
            tooltip: 'Series type',
            icon: const Icon(Icons.candlestick_chart),
            initialValue: _type,
            onSelected: _switchType,
            itemBuilder: (_) => [
              for (final t in MainType.values)
                PopupMenuItem(value: t, child: Text(t.name)),
            ],
          ),
          PopupMenuButton<PriceScaleMode>(
            tooltip: 'Price scale mode',
            icon: const Icon(Icons.straighten),
            initialValue: _mode,
            onSelected: _switchMode,
            itemBuilder: (_) => [
              for (final m in PriceScaleMode.values)
                PopupMenuItem(value: m, child: Text(m.name)),
            ],
          ),
          IconButton(
            tooltip: 'Fit content',
            icon: const Icon(Icons.fit_screen),
            onPressed: () => _chart.timeScale().fitContent(),
          ),
          IconButton(
            tooltip: 'Go to real time',
            icon: const Icon(Icons.last_page),
            onPressed: () => _chart.timeScale().scrollToRealTime(),
          ),
          IconButton(
            tooltip: 'Theme',
            icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () {
              setState(() => _dark = !dark);
              _applyTheme(!dark);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              color: _chart.options.layout.backgroundColor,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: DefaultTextStyle(
                style: TextStyle(
                  color: _chart.options.layout.textColor,
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                child: bar == null
                    ? const Text(' ')
                    : Wrap(
                        spacing: 10,
                        children: [
                          _Legend('O', bar.open, color, precision),
                          _Legend('H', bar.high, color, precision),
                          _Legend('L', bar.low, color, precision),
                          _Legend('C', bar.close, color, precision),
                          if (vol != null && vol.value > 0)
                            Text(
                              'Vol ${(vol.value / 1000).toStringAsFixed(1)}K',
                            ),
                          if (rsiValue != null)
                            _Legend(
                              'RSI',
                              rsiValue,
                              const Color(0xFF7E57C2),
                              2,
                            ),
                        ],
                      ),
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  SwmChart(controller: _chart),
                  if (_loading)
                    const Center(child: CircularProgressIndicator()),
                ],
              ),
            ),
            if (_userRole == 'user')
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.red,
                        ),
                        onPressed: () => _showOrderDialog('sell'),
                        child: const Text('SELL'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.green,
                        ),
                        onPressed: () => _showOrderDialog('buy'),
                        child: const Text('BUY'),
                      ),
                    ),
                  ],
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
          TextSpan(text: '$label '),
          TextSpan(
            text: value.toStringAsFixed(precision),
            style: TextStyle(color: color),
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
  );
  Timer? _ticks;
  String _interval = '1h';
  String? _saved;
  bool _loading = true;
  bool _indicatorsAdded = false;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    _applyPriceFormat();
    selection.addListener(_onAssetChanged);
    _load(_interval);
    _ticks = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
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
    pro.symbol = selection.asset.symbol;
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
    if (!_indicatorsAdded) {
      _indicatorsAdded = true;
      pro.addIndicator(IndicatorCatalog.byId('ema')!, values: {'period': 50});
      pro.addIndicator(IndicatorCatalog.byId('supertrend')!);
      pro.addIndicator(IndicatorCatalog.byId('rsi')!);
      pro.chart.panes()[0].setStretchFactor(2.5);
    }
    final bars = pro.bars;
    final n = bars.length;
    if (n < 120 || pro.drawings.drawings.isNotEmpty) return;
    final last = bars.last.close;
    pro.drawings.add(
      PositionDrawing(
        id: 'long',
        anchors: [
          DrawingAnchor((n - 48).toDouble(), bars[n - 48].close),
          DrawingAnchor((n - 22).toDouble(), bars[n - 48].close * 1.012),
        ],
      )..completed(),
    );
    if (data.hasVolume) {
      pro.drawings.add(
        AnchoredVwapDrawing(
          id: 'vwap',
          anchors: [DrawingAnchor((n - 110).toDouble(), 0)],
          source: pro.mainSeries,
          volume: pro.volumeSeries,
        ),
      );
    }
    pro.trading.add(
      TradingLine(
        id: 'alert',
        kind: TradingLineKind.alert,
        price: last * 1.018,
        label: 'Alert',
      ),
    );
  }

  Future<void> _tick() async {
    if (_loading || pro.bars.isEmpty) return;
    final symbol = selection.asset.symbol;
    final price = await BiquoteService.fetchLatestPrice(symbol);
    if (price == null ||
        !mounted ||
        _loading ||
        pro.bars.isEmpty ||
        symbol != selection.asset.symbol)
      return;
    final bar = mergeTick(pro.bars.last, price, _interval);
    if (bar != null) pro.update(bar);
  }

  void _save() {
    _saved = jsonEncode(pro.saveState());
    _snack(
      'Saved ${_saved!.length} bytes: ${pro.indicators.length} indicators, ${pro.drawings.drawings.length} drawings',
    );
  }

  void _restore() {
    final saved = _saved;
    if (saved == null) return _snack('Nothing saved yet');
    pro.restoreState(jsonDecode(saved) as Map<String, Object?>);
    _snack('Restored');
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );

  @override
  void dispose() {
    selection.removeListener(_onAssetChanged);
    _ticks?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      SwmProChart(
        controller: pro,
        intervals: _intervals,
        onIntervalChanged: _load,
        onSymbolTap: () => _snack('Pick the asset in the Watchlist tab'),
        actions: [
          IconButton(
            tooltip: 'Save chart',
            icon: const Icon(Icons.save_outlined),
            onPressed: _save,
          ),
          IconButton(
            tooltip: 'Restore chart',
            icon: const Icon(Icons.restore),
            onPressed: _restore,
          ),
        ],
      ),
      if (_loading) const Center(child: CircularProgressIndicator()),
    ],
  );
}

// ============================================================
// ۱۲. WatchlistScreen
// ============================================================
class WatchlistScreen extends StatefulWidget {
  const WatchlistScreen({super.key});
  @override
  State<WatchlistScreen> createState() => _WatchlistScreenState();
}

class _WatchlistScreenState extends State<WatchlistScreen> {
  final Map<String, List<double>> _prices = {};
  final Map<String, double> _last = {};
  Timer? _priceTimer;
  Timer? _sparkTimer;

  @override
  void initState() {
    super.initState();
    selection.addListener(_onSelection);
    _loadSparklines();
    _loadPrices();
    _priceTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _loadPrices(),
    );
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

  Future<void> _loadPrices() async {
    await Future.wait([
      for (final a in kAssets)
        BiquoteService.fetchLatestPrice(a.symbol).then((p) {
          if (p == null || !mounted) return;
          setState(() => _last[a.symbol] = p);
        }),
    ]);
  }

  @override
  void dispose() {
    selection.removeListener(_onSelection);
    _priceTimer?.cancel();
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
      leading: CircleAvatar(radius: 6, backgroundColor: a.color),
      minLeadingWidth: 12,
      title: Text(
        a.symbol,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(a.displayName),
      trailing: trailing,
    );
  }
}
