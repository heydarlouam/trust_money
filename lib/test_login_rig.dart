import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: 'https://qbnwvshmbulwznxifmpe.supabase.co',
    anonKey: 'sb_publishable_77kaIpI7ern3_Nir1u8k1g_M7T6kmUo',
  );
  runApp(const MyApp());
}

final supabase = Supabase.instance.client;

// ============================================================
// اپ اصلی و تم سفید-قرمز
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
      home: const AuthGate(),
    );
  }
}

// ============================================================
// AuthGate: مدیریت وضعیت لاگین
// ============================================================
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = snapshot.data?.session ?? supabase.auth.currentSession;
        if (session == null) {
          return const AuthPage();
        }
        return const ProfilePage();
      },
    );
  }
}

// ============================================================
// AuthPage: ثبت‌نام و ورود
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

    // ۱. اول Rate Limit را چک کن
    try {
      final allowed = await supabase.rpc(
        'check_and_increment_rate_limit',
        params: {
          'p_identifier': email,
          'p_type': 'email',
          'p_max_attempts': 3, // برای تست، ۳ بار
          'p_window_minutes': 15,
        },
      );

      debugPrint('========= RATE LIMIT CHECK =========');
      debugPrint('Email: $email');
      debugPrint('Allowed: $allowed');
      debugPrint('====================================');

      if (allowed != true) {
        setState(() {
          _errorMessage =
              'Too many attempts. Your account is temporarily blocked. Please try again later.';
          _loading = false;
        });
        return; // اگر بلاک بود، اصلاً لاگین نکن
      }
    } catch (e) {
      debugPrint('❌ Rate limit RPC error: $e');
      // اگر RPC خطا داد، به هر حال اجازه بده ادامه یابد
    }

    // ۲. حالا درخواست اصلی را بفرست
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
      debugPrint('========= ❌ AUTH ERROR =========');
      debugPrint('Status Code: ${e.statusCode}');
      debugPrint('Code: ${e.code}');
      debugPrint('Message: ${e.message}');
      debugPrint('=================================');

      setState(() => _errorMessage = _mapAuthError(e));
    } catch (e) {
      debugPrint('❌ UNEXPECTED ERROR: $e');
      setState(() => _errorMessage = 'An unexpected error occurred.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _mapAuthError(AuthException e) {
    final code = e.code?.toLowerCase() ?? '';
    final message = e.message.toLowerCase();

    // اولویت اول: Rate Limit (چه از سمت Hook و چه از سمت Supabase)
    if (e.statusCode == '429' ||
        message.contains('too many') ||
        message.contains('rate limit') ||
        message.contains('blocked') ||
        message.contains('try again later')) {
      return 'Too many attempts. Your account is temporarily blocked. Please try again later.';
    }
    if (code == 'user_already_exists' ||
        message.contains('already registered')) {
      return 'An account with this email already exists.';
    }
    if (code == 'weak_password' || message.contains('password')) {
      return 'Password is too weak. Please use a stronger password.';
    }
    if (code == 'email_address_invalid' || message.contains('email address')) {
      return 'The email address is invalid.';
    }
    if (code == 'invalid_credentials' || message.contains('invalid login')) {
      return 'Invalid email or password.';
    }
    if (code == 'email_not_confirmed' || message.contains('not confirmed')) {
      return 'Please confirm your email address.';
    }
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
                      if (v == null || v.trim().isEmpty) {
                        return 'Please enter your email';
                      }
                      if (!RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(v.trim())) {
                        return 'Please enter a valid email address';
                      }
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
                      if (v == null || v.isEmpty) {
                        return 'Please enter your password';
                      }
                      if (v.length < 6) {
                        return 'Password must be at least 6 characters';
                      }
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
// ProfilePage: نمایش و ویرایش پروفایل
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
      if (user == null) {
        if (mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const AuthPage()),
            (_) => false,
          );
        }
        return;
      }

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
      debugPrint('❌ Profile load error: $e');
      setState(() {
        _error = 'Failed to load profile. Please pull to refresh.';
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
    } on AuthException catch (e) {
      debugPrint('❌ Save name error: ${e.message}');
      setState(() => _error = e.message);
    } catch (e) {
      debugPrint('❌ Save name error: $e');
      setState(() => _error = 'Failed to update profile. Please try again.');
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

    if (confirmed == true) {
      await supabase.auth.signOut();
    }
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
