import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/core/supabase_client.dart';
import 'package:trust_money/core/text_formatters.dart';
import 'package:trust_money/features/profile/admin_tickets_screen.dart';
import 'package:trust_money/features/profile/profile_widgets.dart';
import 'package:trust_money/features/profile/tickets_screen.dart';
import 'package:trust_money/features/profile/unread_controller.dart';
import 'package:trust_money/features/wallet/deposit_screen.dart';
import 'package:trust_money/features/wallet/transactions_screen.dart';
import 'package:trust_money/features/wallet/withdraw_screen.dart';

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
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    // همان الگوی ریل‌تایم صفحات Trading/Positions: پولینگ سبک برای
    // به‌روزرسانی خودکار بالانس و اطلاعات پروفایل بدون نیاز به رفرش دستی.
    _timer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _loadProfile(silent: true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _nameController.dispose();
    _adminEmailCtrl.dispose();
    _adminAmountCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final user = supabase.auth.currentUser;
      if (user == null) return;
      final data = await supabase
          .from('profiles')
          .select('id, full_name, balance, role, created_at')
          .eq('id', user.id)
          .single();
      if (!mounted) return;
      final newRole = data['role'] as String?;
      final oldRole = _profile?['role'] as String?;
      setState(() {
        _profile = data;
        _nameController.text = (data['full_name'] as String?) ?? '';
        _loading = false;
      });
      if (newRole == 'admin') _loadUsers();
      if (newRole != oldRole) {
        UnreadController.instance.initialize(admin: newRole == 'admin');
      }
    } catch (e) {
      if (!silent && mounted) {
        setState(() {
          _error = 'Failed to load profile.';
          _loading = false;
        });
      }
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
