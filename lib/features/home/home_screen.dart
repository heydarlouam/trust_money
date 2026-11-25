import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/core/supabase_client.dart';
import 'package:trust_money/features/auth/auth_screen.dart';
import 'package:trust_money/features/history/history_screen.dart';
import 'package:trust_money/features/positions/positions_screen.dart';
import 'package:trust_money/features/pro/pro_screen.dart';
import 'package:trust_money/features/profile/profile_models.dart';
import 'package:trust_money/features/profile/ticket_chat_screen.dart';
import 'package:trust_money/features/profile/unread_controller.dart';
import 'package:trust_money/features/trading/trading_screen.dart';
import 'package:trust_money/features/watchlist/watchlist_screen.dart';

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
