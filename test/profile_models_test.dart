import 'package:flutter_test/flutter_test.dart';
import 'package:trust_money/core/helpers.dart';
import 'package:trust_money/core/runflare_client.dart';

import 'package:trust_money/features/profile/profile_models.dart';

void main() {
  group('capitalize', () {
    test('capitalizes first letter and lowercases the rest', () {
      expect(capitalize(''), '');
      expect(capitalize('hello'), 'Hello');
      expect(capitalize('HELLO'), 'Hello');
      expect(capitalize('hELLo wORLD'), 'Hello world');
    });
  });

  group('fmtAmount', () {
    test('returns em dash for null/invalid', () {
      expect(fmtAmount(null), '—');
      expect(fmtAmount('abc'), '—');
    });

    test('trims trailing zeros', () {
      expect(fmtAmount(0), '0');
      expect(fmtAmount(1234.5), '1234.5');
      expect(fmtAmount(1234.500000), '1234.5');
      expect(fmtAmount(1.23456789), '1.234568');
      expect(fmtAmount('42.000'), '42');
    });

    test('respects maxDecimals', () {
      expect(fmtAmount(1.23456, maxDecimals: 2), '1.23');
      expect(fmtAmount(1.235, maxDecimals: 2), '1.24');
    });
  });

  group('fmtDateTime / fmtDateOnly', () {
    test('formats date and time', () {
      final dt = DateTime(2025, 3, 5, 9, 7);
      expect(fmtDateTime(dt), 'Mar 5, 2025 09:07');
      expect(fmtDateOnly(dt), 'Mar 5, 2025');
    });

    test('returns em dash for null', () {
      expect(fmtDateTime(null), '—');
      expect(fmtDateOnly(null), '—');
    });
  });

  group('friendlyApiError', () {
    test('returns PostgrestException message verbatim', () {
      final e = RunflareApiException(
        'duplicate key value violates unique constraint',
        code: '23505',
      );
      expect(friendlyApiError(e), e.message);
    });

    test('maps expired session', () {
      expect(
        friendlyApiError(Exception('JWT expired')),
        'Your session has expired. Please sign in again.',
      );
      expect(
        friendlyApiError(Exception('Not authenticated')),
        'Your session has expired. Please sign in again.',
      );
    });

    test('maps permission denied', () {
      expect(
        friendlyApiError(Exception('permission denied for table')),
        'You do not have permission to perform this action.',
      );
    });

    test('maps network errors', () {
      expect(
        friendlyApiError(Exception('ClientException: Connection closed')),
        'Network error. Please check your connection and try again.',
      );
    });

    test('falls back with a period', () {
      expect(friendlyApiError(Exception('boom')), 'Something went wrong.');
      expect(
        friendlyApiError(Exception('boom'), fallback: 'Try again'),
        'Try again.',
      );
    });
  });

  group('WalletModel.fromJson', () {
    test('parses all fields', () {
      final w = WalletModel.fromJson({
        'id': 'wallet-1',
        'name': 'Bitcoin',
        'currency': 'BTC',
        'network': 'Bitcoin',
        'wallet_address': 'bc1qxyz',
        'image_url': 'https://example.com/btc.png',
        'is_active': true,
        'display_order': 3,
      });
      expect(w.id, 'wallet-1');
      expect(w.name, 'Bitcoin');
      expect(w.currency, 'BTC');
      expect(w.network, 'Bitcoin');
      expect(w.walletAddress, 'bc1qxyz');
      expect(w.imageUrl, 'https://example.com/btc.png');
      expect(w.isActive, isTrue);
      expect(w.displayOrder, 3);
    });

    test('applies defaults for missing fields', () {
      final w = WalletModel.fromJson({'id': 'w'});
      expect(w.name, '');
      expect(w.currency, '');
      expect(w.network, '');
      expect(w.walletAddress, '');
      expect(w.imageUrl, isNull);
      expect(w.isActive, isFalse);
      expect(w.displayOrder, 0);
    });
  });

  group('TransactionModel.fromJson', () {
    test('parses all fields', () {
      final t = TransactionModel.fromJson({
        'id': 'tx-1',
        'user_id': 'user-1',
        'type': 'withdraw',
        'amount': 250.5,
        'currency': 'USDT',
        'network': 'TRC20',
        'status': 'processing',
        'destination_address': 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzDjLj1t',
        'deposit_wallet_address': 'bc1qwork',
        'tx_hash': 'abc123',
        'description': 'Manual withdrawal',
        'admin_note': 'OK',
        'created_at': '2025-11-20T10:30:00Z',
        'updated_at': '2025-11-21T11:00:00Z',
        'balance_at_request': 1000.0,
      });
      expect(t.id, 'tx-1');
      expect(t.userId, 'user-1');
      expect(t.type, 'withdraw');
      expect(t.amount, 250.5);
      expect(t.currency, 'USDT');
      expect(t.network, 'TRC20');
      expect(t.status, 'processing');
      expect(t.destinationAddress, startsWith('TR7NHq'));
      expect(t.depositWalletAddress, 'bc1qwork');
      expect(t.txHash, 'abc123');
      expect(t.description, 'Manual withdrawal');
      expect(t.adminNote, 'OK');
      expect(t.createdAt, isNotNull);
      expect(t.updatedAt, isNotNull);
      expect(t.balanceAtRequest, 1000.0);
    });

    test('parses decimal values encoded as API strings', () {
      final t = TransactionModel.fromJson({
        'id': 'tx-string',
        'amount': '250.75',
        'balance_at_request': '1000.25',
      });
      expect(t.amount, 250.75);
      expect(t.balanceAtRequest, 1000.25);
    });

    test('defaults type/status and handles blank amount', () {
      final t = TransactionModel.fromJson({'id': 'tx-2'});
      expect(t.type, '');
      expect(t.status, 'pending');
      expect(t.amount, isNull);
      expect(t.currency, '');
      expect(t.createdAt, isNull);
      expect(t.balanceAtRequest, isNull);
    });
  });

  group('TicketMessageModel.fromJson', () {
    test('parses all fields', () {
      final m = TicketMessageModel.fromJson({
        'id': 'msg-1',
        'ticket_id': 'ticket-1',
        'sender_id': 'user-1',
        'sender_role': 'user',
        'message': 'Hello support',
        'created_at': '2025-11-25T08:00:00Z',
      });
      expect(m.id, 'msg-1');
      expect(m.ticketId, 'ticket-1');
      expect(m.senderId, 'user-1');
      expect(m.senderRole, 'user');
      expect(m.message, 'Hello support');
      expect(m.createdAt, isNotNull);
    });

    test('applies defaults', () {
      final m = TicketMessageModel.fromJson({'id': 'msg-2'});
      expect(m.ticketId, '');
      expect(m.senderId, isNull);
      expect(m.senderRole, isNull);
      expect(m.message, '');
      expect(m.createdAt, isNull);
    });
  });

  group('TicketModel.fromJson', () {
    test('parses all fields', () {
      final t = TicketModel.fromJson({
        'id': 'ticket-1',
        'user_id': 'user-1',
        'subject': 'Cannot withdraw',
        'category': 'Withdrawals',
        'status': 'in_progress',
        'priority': 'high',
        'created_at': '2025-11-24T09:00:00Z',
        'updated_at': '2025-11-25T09:00:00Z',
        'closed_at': null,
        'closed_by': null,
      });
      expect(t.id, 'ticket-1');
      expect(t.userId, 'user-1');
      expect(t.subject, 'Cannot withdraw');
      expect(t.category, 'Withdrawals');
      expect(t.status, 'in_progress');
      expect(t.priority, 'high');
      expect(t.createdAt, isNotNull);
      expect(t.updatedAt, isNotNull);
      expect(t.closedAt, isNull);
      expect(t.closedBy, isNull);
      expect(t.lastMessage, isNull);
      expect(t.lastMessageAt, isNull);
    });

    test('applies defaults', () {
      final t = TicketModel.fromJson({'id': 'ticket-2'});
      expect(t.status, 'open');
      expect(t.priority, 'normal');
      expect(t.subject, '');
      expect(t.category, '');
    });

    test('picks the latest message when messages are provided', () {
      final t = TicketModel.fromJson(
        {'id': 'ticket-3'},
        messages: [
          TicketMessageModel.fromJson({
            'id': 'm1',
            'ticket_id': 'ticket-3',
            'message': 'older',
            'created_at': '2025-11-24T08:00:00Z',
          }),
          TicketMessageModel.fromJson({
            'id': 'm2',
            'ticket_id': 'ticket-3',
            'message': 'newest',
            'created_at': '2025-11-25T08:00:00Z',
          }),
        ],
      );
      expect(t.lastMessage, 'newest');
      expect(t.lastMessageAt, isNotNull);
    });
  });

  group('TicketMessageModel', () {
    test('parses read_at', () {
      final m = TicketMessageModel.fromJson({
        'id': 'msg-1',
        'ticket_id': 'ticket-1',
        'sender_role': 'admin',
        'message': 'hello',
        'read_at': '2025-11-25T10:00:00Z',
      });
      expect(m.readAt, isNotNull);
      expect(m.senderRole, 'admin');
    });

    test('read_at defaults to null', () {
      final m = TicketMessageModel.fromJson({'id': 'msg-2'});
      expect(m.readAt, isNull);
    });

    test('copyWith replaces readAt', () {
      final m = TicketMessageModel.fromJson({'id': 'msg-3'});
      final now = DateTime.now();
      final updated = m.copyWith(readAt: now);
      expect(updated.readAt, now);
      expect(updated.id, 'msg-3');
    });
  });
}
