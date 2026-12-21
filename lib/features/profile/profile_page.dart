import 'dart:async';

import 'package:flutter/material.dart';
import 'package:trust_money/core/runflare_client.dart';
import 'package:provider/provider.dart';

import 'package:trust_money/features/profile/profile_provider.dart';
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
  late final ProfileProvider _provider;
  Timer? _timer;

  // Reads are forwarded to the feature provider so the build methods keep
  // working unchanged; mutations go through ProfileProvider methods.
  Map<String, dynamic>? get _profile => _provider.profile;
  bool get _loading => _provider.loading;
  bool get _saving => _provider.saving;
  bool get _editing => _provider.editing;
  String? get _error => _provider.error;
  String? get _successMessage => _provider.successMessage;

  @override
  void initState() {
    super.initState();
    _provider = ProfileProvider()..addListener(_onProfileChanged);
    _provider.loadProfile();
    // همان الگوی ریل‌تایم صفحات Trading/Positions: پولینگ سبک برای
    // به‌روزرسانی خودکار بالانس و اطلاعات پروفایل بدون نیاز به رفرش دستی.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _autoRefresh());
  }

  Future<void> _autoRefresh() async {
    await _provider.loadProfile(silent: true);
  }

  void _onProfileChanged() {
    if (mounted) setState(() {});
    final name = _provider.profile?['full_name'] as String?;
    if (name != null && name != _nameController.text) {
      _nameController.text = name;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _provider.removeListener(_onProfileChanged);
    _provider.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submitName() async {
    await _provider.saveName(_nameController.text.trim());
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
    if (confirmed == true) await runflare.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = runflare.auth.currentUser;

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
                onPressed: () => _provider.clearError(),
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
                      onPressed: () => _provider.beginEdit(),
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
                              _provider.cancelEdit();
                              _nameController.text =
                                  (_profile?['full_name'] as String?) ?? '';
                            },
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _saving ? null : _submitName,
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
      return [
        const _SectionHeader(icon: Icons.support_agent, title: 'Support'),
        const SizedBox(height: 10),
        Consumer<UnreadController>(
          builder: (context, unread, _) {
            final count = unread.totalUnread;
            return ProfileModuleCard(
              icon: Icons.chat_bubble_outline,
              title: 'Support Tickets',
              subtitle: 'Contact support and track your requests',
              trailingBadge: count > 0
                  ? (count >= 100 ? '99+' : '$count')
                  : null,
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const TicketsScreen())),
            );
          },
        ),
      ];
    }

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
            onPressed: _loading ? null : _provider.loadProfile,
          ),
          IconButton(icon: const Icon(Icons.logout), onPressed: _signOut),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _provider.loadProfile,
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
}

// ============================================================
// ۱۰. TradingScreen (با دکمه‌های سفارش)
// ============================================================
