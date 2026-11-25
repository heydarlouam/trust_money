import 'package:flutter/material.dart';

import 'package:trust_money/core/helpers.dart';
import 'package:trust_money/core/theme.dart';
import 'package:trust_money/features/profile/profile_models.dart';
import 'package:trust_money/features/profile/profile_widgets.dart';
import 'package:trust_money/features/profile/ticket_chat_screen.dart';
import 'package:trust_money/features/profile/unread_controller.dart';

/// Admin-side support ticket list.
///
/// Shows all tickets (not just the current user's) with the number of unread
/// user messages per ticket. Opening a chat marks those messages as read for
/// the whole admin team via the existing RPC.
class AdminTicketsScreen extends StatefulWidget {
  const AdminTicketsScreen({super.key});

  @override
  State<AdminTicketsScreen> createState() => _AdminTicketsScreenState();
}

class _AdminTicketsScreenState extends State<AdminTicketsScreen> {
  List<TicketModel> _tickets = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tickets = await fetchAdminTickets();
      await UnreadController.instance.refresh();
      if (!mounted) return;
      setState(() {
        _tickets = tickets;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlySupabaseError(e, fallback: 'Failed to load tickets');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Admin Support Tickets')),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ErrorState(message: _error!, onRetry: _load);
    }
    if (_tickets.isEmpty) {
      return const EmptyState(
        icon: Icons.support_agent,
        title: 'No tickets yet',
        subtitle: 'Tickets created by users will appear here.',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: _tickets.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final ticket = _tickets[i];
          return ListenableBuilder(
            listenable: UnreadController.instance,
            builder: (context, _) => _AdminTicketCard(
              ticket: ticket,
              unread: UnreadController.instance.unreadForTicket(ticket.id),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TicketChatScreen(
                    ticketId: ticket.id,
                    viewerRole: 'admin',
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AdminTicketCard extends StatelessWidget {
  const _AdminTicketCard({
    required this.ticket,
    required this.unread,
    required this.onTap,
  });

  final TicketModel ticket;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      color: unread > 0 ? Colors.red.withValues(alpha: 0.06) : null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      ticket.subject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TicketStatusBadge(ticket.status),
                  if (unread > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.red.shade700,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        unread >= 100 ? '99+' : '$unread',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  PriorityBadge(ticket.priority),
                  const Spacer(),
                  if (ticket.lastMessageAt != null)
                    Text(
                      fmtDateTime(ticket.lastMessageAt!),
                      style: const TextStyle(color: kGreyText, fontSize: 11.5),
                    ),
                ],
              ),
              if (ticket.lastMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  ticket.lastMessage!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kGreyText, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
