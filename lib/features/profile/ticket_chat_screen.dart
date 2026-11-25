import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/core/helpers.dart';
import 'package:trust_money/core/supabase_client.dart';
import 'package:trust_money/core/theme.dart';
import 'package:trust_money/features/profile/profile_models.dart';
import 'package:trust_money/features/profile/profile_widgets.dart';
import 'package:trust_money/features/profile/unread_controller.dart';

class TicketChatScreen extends StatefulWidget {
  const TicketChatScreen({
    super.key,
    required this.ticketId,
    this.viewerRole = 'user',
  });

  final String ticketId;

  /// 'user' when a regular user views the chat, 'admin' for the admin team.
  final String viewerRole;

  @override
  State<TicketChatScreen> createState() => _TicketChatScreenState();
}

class _TicketChatScreenState extends State<TicketChatScreen> {
  final _messageCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  List<TicketMessageModel> _messages = [];
  TicketModel? _ticket;
  bool _loading = true;
  String? _error;
  bool _sending = false;
  bool _markingRead = false;

  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    UnreadController.instance.setActiveChat(widget.ticketId);
    _loadAll();
  }

  @override
  void dispose() {
    UnreadController.instance.setActiveChat(null);
    final ch = _channel;
    if (ch != null) {
      unawaited(supabase.removeChannel(ch));
    }
    _messageCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  // Oldest first — the list must read top-to-bottom as oldest → newest, so
  // new messages appear at the bottom, like a standard chat.
  int _compareMessages(TicketMessageModel a, TicketMessageModel b) {
    final t = (a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
      b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
    if (t != 0) return t;
    return a.id.compareTo(b.id);
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Fetch ticket metadata (status) via existing data layer.
      final tickets = widget.viewerRole == 'admin'
          ? await fetchAdminTickets()
          : await fetchTickets();
      TicketModel? ticket;
      for (final t in tickets) {
        if (t.id == widget.ticketId) {
          ticket = t;
          break;
        }
      }
      final messages = await fetchTicketMessages(widget.ticketId);
      if (!mounted) return;
      setState(() {
        _ticket = ticket;
        _messages = messages..sort(_compareMessages);
        _loading = false;
      });
      _scrollToBottom();
      _setupRealtime();
      _markIncomingRead();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlySupabaseError(
          e,
          fallback: 'Failed to load conversation',
        );
        _loading = false;
      });
    }
  }

  void _setupRealtime() {
    try {
      final channel = supabase.channel('ticket_${widget.ticketId}');
      channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'ticket_messages',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'ticket_id',
          value: widget.ticketId,
        ),
        callback: (payload) {
          if (!mounted) return;
          final data = payload.newRecord;
          if (data.isEmpty) return;
          final msg = TicketMessageModel.fromJson(data);
          setState(() {
            final exists = _messages.any((m) => m.id == msg.id);
            if (!exists) {
              _messages.add(msg);
              _messages.sort(_compareMessages);
            }
          });
          _scrollToBottom();
          _markIncomingRead();
        },
      );
      channel.onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'ticket_messages',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'ticket_id',
          value: widget.ticketId,
        ),
        callback: (payload) {
          if (!mounted) return;
          final data = payload.newRecord;
          if (data.isEmpty) return;
          final updated = TicketMessageModel.fromJson(data);
          setState(() {
            for (var i = 0; i < _messages.length; i++) {
              if (_messages[i].id == updated.id) {
                _messages[i] = updated;
                break;
              }
            }
          });
        },
      );
      channel.subscribe();
      _channel = channel;
    } catch (_) {
      // Realtime unavailable (e.g. network) — manual refresh still works.
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final text = _messageCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    final ticket = _ticket;
    if (ticket != null && ticket.status == 'closed') {
      showTopToast(
        context,
        'This ticket is closed and cannot receive new messages',
      );
      return;
    }
    setState(() => _sending = true);
    try {
      await insertTicketMessage(widget.ticketId, text);
      _messageCtrl.clear();
      // Reload so the list is authoritative (works with or without realtime).
      final messages = await fetchTicketMessages(widget.ticketId);
      if (mounted) {
        setState(() => _messages = messages..sort(_compareMessages));
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        showTopToast(
          context,
          friendlySupabaseError(e, fallback: 'Failed to send message'),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Marks all currently-unread *incoming* messages read via the RPC, then
  /// updates local state and clears the unread counts. Guarded so concurrent
  /// calls (real-time arrivals while the chat is open) never trigger duplicate
  /// RPC calls.
  Future<void> _markIncomingRead() async {
    if (_markingRead) return;
    final unread = _messages.any(
      (m) => m.senderRole != widget.viewerRole && m.readAt == null,
    );
    if (!unread) return;
    _markingRead = true;
    try {
      await markTicketMessagesRead(widget.ticketId);
      if (!mounted) return;
      final now = DateTime.now();
      setState(() {
        for (var i = 0; i < _messages.length; i++) {
          final m = _messages[i];
          if (m.senderRole != widget.viewerRole && m.readAt == null) {
            _messages[i] = m.copyWith(readAt: now);
          }
        }
      });
      await UnreadController.instance.markTicketRead(widget.ticketId);
    } catch (_) {
      // Failure is non-fatal; counts reconcile on the next refresh.
    } finally {
      _markingRead = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final closed = _ticket != null && _ticket!.status == 'closed';
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _ticket != null ? _ticket!.subject : 'Ticket',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
            if (_ticket != null)
              Text(
                'Status: ${capitalize(_ticket!.status)}',
                style: const TextStyle(fontSize: 11.5, color: kGreyText),
              ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _loading ? null : _loadAll,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _buildBody(closed),
    );
  }

  Widget _buildBody(bool closed) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ErrorState(message: _error!, onRetry: _loadAll);
    }
    return Column(
      children: [
        if (closed)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: InfoBanner(
              icon: Icons.lock_outline,
              message:
                  'This ticket has been closed. You cannot send new messages, '
                  'but you can still read the conversation below.',
              color: Color(0xFF4FC3F7),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadAll,
            child: _messages.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: 120),
                      EmptyState(
                        icon: Icons.chat_bubble_outline,
                        title: 'No messages yet',
                        subtitle:
                            'Send a message to start the conversation with support.',
                      ),
                    ],
                  )
                : ListView.builder(
                    controller: _scrollCtrl,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, i) {
                      final msg = _messages[i];
                      return _MessageBubble(
                        message: msg,
                        viewerRole: widget.viewerRole,
                      );
                    },
                  ),
          ),
        ),
        _Composer(
          controller: _messageCtrl,
          disabled: closed,
          sending: _sending,
          onSend: _send,
        ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, required this.viewerRole});

  final TicketMessageModel message;
  final String viewerRole;

  @override
  Widget build(BuildContext context) {
    final isOwn = message.senderRole == viewerRole;
    return Align(
      alignment: isOwn ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        decoration: BoxDecoration(
          color: isOwn
              ? Colors.red.withValues(alpha: 0.16)
              : const Color(0xFF2A2E39),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isOwn ? 16 : 4),
            bottomRight: Radius.circular(isOwn ? 4 : 16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.message,
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 4),
            Text(
              fmtDateTime(message.createdAt),
              style: const TextStyle(color: kGreyText, fontSize: 10.5),
            ),
            if (isOwn && message.readAt != null) ...[
              const SizedBox(height: 2),
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.done_all, size: 13, color: Color(0xFF26A69A)),
                  SizedBox(width: 3),
                  Text(
                    'Read',
                    style: TextStyle(
                      color: Color(0xFF26A69A),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.disabled,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool disabled;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: const BoxDecoration(
        color: kCardColor,
        border: Border(top: BorderSide(color: Color(0xFF1B1E27))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              enabled: !disabled,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: disabled ? 'Ticket closed' : 'Write a message…',
                filled: true,
                fillColor: const Color(0xFF1B1E27),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            onPressed: disabled || sending ? null : onSend,
            icon: sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.send),
            tooltip: 'Send',
            style: IconButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
