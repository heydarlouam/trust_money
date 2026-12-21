import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:trust_money/core/runflare_client.dart';

import 'package:trust_money/features/profile/profile_models.dart';

/// App-wide unread ticket-message state.
///
/// - Owns the global Realtime subscription for new `ticket_messages` inserts.
/// - Keeps the total unread count and per-ticket counts in sync.
/// - Marks tickets read through the `mark_ticket_messages_read` RPC.
/// - Fires [onIncomingMessage] for in-app notifications when the relevant
///   chat is NOT currently open.
class UnreadController extends ChangeNotifier {
  UnreadController._();

  static final UnreadController instance = UnreadController._();

  bool _initialized = false;
  int _generation = 0;
  int _total = 0;
  final Map<String, int> _perTicket = {};
  String? _activeChatTicketId;
  RealtimeChannel? _channel;
  final _notifiedIds = <String>{};

  /// Set by the app shell to deliver in-app notifications.
  void Function(TicketMessageModel message)? onIncomingMessage;

  bool get isAdmin => false;
  int get totalUnread => _total;
  int unreadForTicket(String ticketId) => _perTicket[ticketId] ?? 0;
  String? get activeChatTicketId => _activeChatTicketId;

  /// Fetches counts and subscribes to Realtime once.
  Future<void> initialize() async {
    if (runflare.auth.currentSession == null) return;
    final generation = _generation;
    await refresh();
    if (generation != _generation ||
        runflare.auth.currentSession == null ||
        _initialized) {
      return;
    }
    _initialized = true;
    _subscribe();
  }

  /// Stops protected polling and clears user-scoped unread state on sign-out.
  void resetForSignOut() {
    _generation++;
    _initialized = false;
    final channel = _channel;
    _channel = null;
    if (channel != null) unawaited(runflare.removeChannel(channel));
    _total = 0;
    _perTicket.clear();
    _notifiedIds.clear();
    _activeChatTicketId = null;
    notifyListeners();
  }

  void setActiveChat(String? ticketId) {
    _activeChatTicketId = ticketId;
  }

  Future<void> refresh() async {
    if (runflare.auth.currentSession == null) return;
    final generation = _generation;
    try {
      final counts = await fetchUnreadCounts();
      if (generation != _generation ||
          runflare.auth.currentSession == null) {
        return;
      }
      _total = counts.total;
      _perTicket.clear();
      _perTicket.addAll(counts.perTicket);
      notifyListeners();
    } catch (_) {
      // Keep the last known counts; a later refresh will retry.
    }
  }

  void _subscribe() {
    if (runflare.auth.currentSession == null || _channel != null) return;
    try {
      final channel = runflare.channel('unread-ticket-messages');
      channel.onTableChanges(
        event: RealtimeEvent.insert,
        schema: 'public',
        table: 'ticket_messages',
        callback: (payload) {
          final data = payload.newRecord;
          if (data.isEmpty) return;
          final msg = TicketMessageModel.fromJson(data.cast<String, dynamic>());
          _handleNewMessage(msg);
        },
      );
      _channel = channel;
      channel.subscribe();
    } catch (_) {
      // Realtime unavailable (e.g. network) — manual refresh still works.
    }
  }

  void _handleNewMessage(TicketMessageModel msg) {
    // Never count/notify messages sent by our own side (the user).
    if (msg.senderRole == 'user') return;
    // Chat already open: the chat screen marks it read; no badge/notification.
    if (_activeChatTicketId == msg.ticketId) return;

    _perTicket[msg.ticketId] = (_perTicket[msg.ticketId] ?? 0) + 1;
    _total += 1;
    notifyListeners();

    if (!_notifiedIds.add(msg.id)) return; // dedupe redelivered events
    if (_notifiedIds.length > 50) {
      _notifiedIds.remove(_notifiedIds.first);
    }
    onIncomingMessage?.call(msg);
  }

  /// Marks [ticketId] read (RPC), clears its local counts, and notifies
  /// listeners. Idempotent: safe to call even when the ticket had no count.
  Future<void> markTicketRead(String ticketId) async {
    if (ticketId.isEmpty) return;
    try {
      await markTicketMessagesRead(ticketId);
      final cleared = _perTicket.remove(ticketId) ?? 0;
      _total -= cleared;
      if (_total < 0) _total = 0;
      notifyListeners();
    } catch (_) {
      // Leave counts as-is; the next refresh will reconcile them.
    }
  }

  @override
  void dispose() {
    unawaited(_channel?.unsubscribe());
    super.dispose();
  }
}
