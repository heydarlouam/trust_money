import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_client.dart';

// ============================================================
// Helpers
// ============================================================

String capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

DateTime? parseDate(dynamic v) {
  if (v == null) return null;
  if (v is DateTime) return v.toLocal();
  final parsed = DateTime.tryParse(v.toString());
  return parsed?.toLocal();
}

/// Formats a numeric value (numeric column from Postgres) with up to
/// [maxDecimals] decimals, trimming trailing zeros.
String fmtAmount(dynamic v, {int maxDecimals = 6}) {
  final n = v is num ? v : num.tryParse(v?.toString() ?? '');
  if (n == null) return '—';
  var s = n.toStringAsFixed(maxDecimals);
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s;
}

String fmtDateTime(dynamic v) {
  final dt = parseDate(v);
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
  String two(int n) => n.toString().padLeft(2, '0');
  return '${months[dt.month - 1]} ${dt.day}, ${dt.year} '
      '${two(dt.hour)}:${two(dt.minute)}';
}

String fmtDateOnly(dynamic v) {
  final dt = parseDate(v);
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
  return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
}

/// Converts raw Supabase errors into understandable user-facing messages.
String friendlySupabaseError(
  Object e, {
  String fallback = 'Something went wrong',
}) {
  if (e is PostgrestException && e.message.isNotEmpty) return e.message;
  final s = e.toString().toLowerCase();
  if (s.contains('jwt expired') ||
      s.contains('not authenticated') ||
      s.contains('invalid api key')) {
    return 'Your session has expired. Please sign in again.';
  }
  if (s.contains('permission denied') || s.contains('row level security')) {
    return 'You do not have permission to perform this action.';
  }
  if (s.contains('network') ||
      s.contains('connection') ||
      s.contains('socket')) {
    return 'Network error. Please check your connection and try again.';
  }
  return '$fallback.';
}

// ============================================================
// Models
// ============================================================

class WalletModel {
  final String id;
  final String name;
  final String currency;
  final String network;
  final String walletAddress;
  final String? imageUrl;
  final bool isActive;
  final int displayOrder;

  const WalletModel({
    required this.id,
    required this.name,
    required this.currency,
    required this.network,
    required this.walletAddress,
    this.imageUrl,
    required this.isActive,
    required this.displayOrder,
  });

  factory WalletModel.fromJson(Map<String, dynamic> json) => WalletModel(
    id: (json['id'] as String?) ?? '',
    name: (json['name'] as String?) ?? '',
    currency: (json['currency'] as String?) ?? '',
    network: (json['network'] as String?) ?? '',
    walletAddress: (json['wallet_address'] as String?) ?? '',
    imageUrl: json['image_url'] as String?,
    isActive: (json['is_active'] as bool?) ?? false,
    displayOrder: (json['display_order'] as num?)?.toInt() ?? 0,
  );
}

class TransactionModel {
  final String id;
  final String userId;
  final String type; // deposit | withdraw
  final double? amount;
  final String currency;
  final String network;
  final String status; // pending | processing | completed | rejected
  final String? destinationAddress;
  final String? depositWalletAddress;
  final String? txHash;
  final String? description;
  final String? adminNote;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final double? balanceAtRequest;

  const TransactionModel({
    required this.id,
    required this.userId,
    required this.type,
    this.amount,
    required this.currency,
    required this.network,
    required this.status,
    this.destinationAddress,
    this.depositWalletAddress,
    this.txHash,
    this.description,
    this.adminNote,
    this.createdAt,
    this.updatedAt,
    this.balanceAtRequest,
  });

  factory TransactionModel.fromJson(Map<String, dynamic> json) {
    return TransactionModel(
      id: (json['id'] as String?) ?? '',
      userId: (json['user_id'] as String?) ?? '',
      type: (json['type'] as String?) ?? '',
      amount: (json['amount'] as num?)?.toDouble(),
      currency: (json['currency'] as String?) ?? '',
      network: (json['network'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'pending',
      destinationAddress: json['destination_address'] as String?,
      depositWalletAddress: json['deposit_wallet_address'] as String?,
      txHash: json['tx_hash'] as String?,
      description: json['description'] as String?,
      adminNote: json['admin_note'] as String?,
      createdAt: parseDate(json['created_at']),
      updatedAt: parseDate(json['updated_at']),
      balanceAtRequest: (json['balance_at_request'] as num?)?.toDouble(),
    );
  }
}

class TicketMessageModel {
  final String id;
  final String ticketId;
  final String? senderId;
  final String? senderRole;
  final String message;
  final DateTime? createdAt;
  final DateTime? readAt;

  const TicketMessageModel({
    required this.id,
    required this.ticketId,
    this.senderId,
    this.senderRole,
    required this.message,
    this.createdAt,
    this.readAt,
  });

  factory TicketMessageModel.fromJson(Map<String, dynamic> json) {
    return TicketMessageModel(
      id: (json['id'] as String?) ?? '',
      ticketId: (json['ticket_id'] as String?) ?? '',
      senderId: json['sender_id'] as String?,
      senderRole: json['sender_role'] as String?,
      message: (json['message'] as String?) ?? '',
      createdAt: parseDate(json['created_at']),
      readAt: parseDate(json['read_at']),
    );
  }

  TicketMessageModel copyWith({DateTime? readAt}) => TicketMessageModel(
    id: id,
    ticketId: ticketId,
    senderId: senderId,
    senderRole: senderRole,
    message: message,
    createdAt: createdAt,
    readAt: readAt ?? this.readAt,
  );
}

class TicketModel {
  final String id;
  final String userId;
  final String subject;
  final String category;
  final String status; // open | in_progress | closed
  final String priority; // low | normal | high | urgent
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? closedAt;
  final String? closedBy;
  final String? lastMessage;
  final DateTime? lastMessageAt;

  const TicketModel({
    required this.id,
    required this.userId,
    required this.subject,
    required this.category,
    required this.status,
    required this.priority,
    this.createdAt,
    this.updatedAt,
    this.closedAt,
    this.closedBy,
    this.lastMessage,
    this.lastMessageAt,
  });

  factory TicketModel.fromJson(
    Map<String, dynamic> json, {
    List<TicketMessageModel>? messages,
  }) {
    TicketMessageModel? last;
    if (messages != null) {
      for (final m in messages) {
        if (last == null ||
            (m.createdAt != null &&
                (last.createdAt == null ||
                    m.createdAt!.isAfter(last.createdAt!)))) {
          last = m;
        }
      }
    }
    return TicketModel(
      id: (json['id'] as String?) ?? '',
      userId: (json['user_id'] as String?) ?? '',
      subject: (json['subject'] as String?) ?? '',
      category: (json['category'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'open',
      priority: (json['priority'] as String?) ?? 'normal',
      createdAt: parseDate(json['created_at']),
      updatedAt: parseDate(json['updated_at']),
      closedAt: parseDate(json['closed_at']),
      closedBy: json['closed_by'] as String?,
      lastMessage: last?.message,
      lastMessageAt: last?.createdAt,
    );
  }
}

// ============================================================
// Data access (Supabase)
// ============================================================

Future<List<WalletModel>> fetchActiveWallets() async {
  final res = await supabase
      .from('wallets')
      .select()
      .eq('is_active', true)
      .order('display_order');
  return [
    for (final row in res as List)
      WalletModel.fromJson((row as Map).cast<String, dynamic>()),
  ];
}

Future<List<TransactionModel>> fetchTransactions() async {
  final user = supabase.auth.currentUser;
  if (user == null) return const [];
  final res = await supabase
      .from('transactions')
      .select()
      .eq('user_id', user.id)
      .order('created_at', ascending: false);
  return [
    for (final row in res as List)
      TransactionModel.fromJson((row as Map).cast<String, dynamic>()),
  ];
}

Future<void> insertTransaction({
  required String type,
  required double amount,
  required String currency,
  required String network,
  String? destinationAddress,
}) async {
  final user = supabase.auth.currentUser;
  if (user == null) throw StateError('Not signed in');
  final payload = <String, dynamic>{
    'user_id': user.id,
    'type': type,
    'amount': amount,
    'currency': currency,
    'network': network,
    'status': 'pending',
    // user_email / balance_at_request / deposit_wallet_address are managed by
    // a database trigger — never sent from the client.
    if (destinationAddress != null && destinationAddress.isNotEmpty)
      'destination_address': destinationAddress,
  };
  await supabase.from('transactions').insert(payload);
}

Future<List<TicketModel>> fetchTickets() async {
  final user = supabase.auth.currentUser;
  if (user == null) return const [];
  final res = await supabase
      .from('tickets')
      .select(
        '*, ticket_messages(id, sender_id, sender_role, message, created_at)',
      )
      .eq('user_id', user.id)
      .order('created_at', ascending: false);
  return [
    for (final row in res as List)
      TicketModel.fromJson(
        (row as Map).cast<String, dynamic>(),
        messages: [
          for (final m in (row['ticket_messages'] as List? ?? const []))
            TicketMessageModel.fromJson((m as Map).cast<String, dynamic>()),
        ],
      ),
  ];
}

/// Creates a ticket (status/priority/user_email set by trigger) and then the
/// user's first message. If the first message fails, the ticket is rolled
/// back best-effort and the error is rethrown so the UI never shows an
/// incomplete ticket as a complete one.
Future<String> createTicket({
  required String subject,
  required String category,
  required String message,
}) async {
  final user = supabase.auth.currentUser;
  if (user == null) throw StateError('Not signed in');
  final res = await supabase
      .from('tickets')
      .insert({'user_id': user.id, 'subject': subject, 'category': category})
      .select('id')
      .single();
  final ticketId = res['id'] as String;
  try {
    await supabase.from('ticket_messages').insert({
      'ticket_id': ticketId,
      'message': message,
    });
  } catch (_) {
    try {
      await supabase.from('tickets').delete().eq('id', ticketId);
    } catch (_) {
      // Delete may be blocked by RLS; the error below is still surfaced.
    }
    rethrow;
  }
  return ticketId;
}

Future<List<TicketMessageModel>> fetchTicketMessages(String ticketId) async {
  final res = await supabase
      .from('ticket_messages')
      .select()
      .eq('ticket_id', ticketId)
      .order('created_at', ascending: true)
      .order('id', ascending: true);
  return [
    for (final row in res as List)
      TicketMessageModel.fromJson((row as Map).cast<String, dynamic>()),
  ];
}

Future<void> insertTicketMessage(String ticketId, String message) async {
  // sender_id / sender_role are set by the database trigger.
  await supabase.from('ticket_messages').insert({
    'ticket_id': ticketId,
    'message': message,
  });
}

/// Lightweight unread counts (total + per-ticket) for the current viewer.
///
/// - [admin] == false → user side: counts unread **admin** messages.
/// - [admin] == true  → admin side: counts unread **user** messages.
///
/// Only `id`/`ticket_id` are fetched (never full messages) and RLS scopes the
/// rows to the tickets the current user is allowed to see.
Future<({int total, Map<String, int> perTicket})> fetchUnreadCounts({
  required bool admin,
}) async {
  final res = await supabase
      .from('ticket_messages')
      .select('id, ticket_id')
      .eq('sender_role', admin ? 'user' : 'admin')
      .isFilter('read_at', null);
  final perTicket = <String, int>{};
  for (final row in res as List) {
    final map = (row as Map).cast<String, dynamic>();
    final ticketId = (map['ticket_id'] as String?) ?? '';
    if (ticketId.isEmpty) continue;
    perTicket[ticketId] = (perTicket[ticketId] ?? 0) + 1;
  }
  return (
    total: perTicket.values.fold(0, (a, b) => a + b),
    perTicket: perTicket,
  );
}

/// Marks all *incoming* unread messages of [ticketId] as read, depending on
/// the caller's role (the RPC decides based on the authenticated user).
Future<void> markTicketMessagesRead(String ticketId) async {
  await supabase.rpc(
    'mark_ticket_messages_read',
    params: {'p_ticket_id': ticketId},
  );
}

/// Admin ticket list — all tickets, not just the current user's.
Future<List<TicketModel>> fetchAdminTickets() async {
  final res = await supabase
      .from('tickets')
      .select(
        '*, ticket_messages(id, sender_id, sender_role, message, created_at)',
      )
      .order('created_at', ascending: false);
  return [
    for (final row in res as List)
      TicketModel.fromJson(
        (row as Map).cast<String, dynamic>(),
        messages: [
          for (final m in (row['ticket_messages'] as List? ?? const []))
            TicketMessageModel.fromJson((m as Map).cast<String, dynamic>()),
        ],
      ),
  ];
}
