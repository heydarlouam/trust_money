import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

/// The Runflare API is the only application data/auth transport.
/// Set RUNFLARE_API_URL at build time, e.g.
/// --dart-define=RUNFLARE_API_URL=https://your-service.runflare.run
const String runflareApiUrl = String.fromEnvironment(
  'RUNFLARE_API_URL',
  defaultValue: 'https://trade.tmtrustmoney.com',
);

class AuthException implements Exception {
  const AuthException(this.message, {this.statusCode, this.code});
  final String message;
  final int? statusCode;
  final String? code;
  @override
  String toString() => message;
}

class RunflareApiException implements Exception {
  const RunflareApiException(
    this.message, {
    this.code,
    this.details,
    this.statusCode,
  });
  final String message;
  final String? code;
  final String? details;
  final int? statusCode;
  @override
  String toString() => message;
}

class UserAttributes {
  const UserAttributes({this.data});
  final Map<String, dynamic>? data;
}

class RunflareUser {
  const RunflareUser({
    required this.id,
    this.email,
    this.fullName,
    this.role,
    this.accountId,
    this.createdAt,
  });

  final String id;
  final String? email;
  final String? fullName;
  final String? role;
  final String? accountId;
  final String? createdAt;

  Map<String, dynamic> get userMetadata => {
        if (fullName != null) 'full_name': fullName,
      };

  factory RunflareUser.fromJson(Map<String, dynamic> json) => RunflareUser(
        id: (json['id'] ?? '').toString(),
        email: json['email']?.toString(),
        fullName: (json['fullName'] ?? json['full_name'])?.toString(),
        role: json['role']?.toString(),
        accountId: (json['accountId'] ?? json['account_id'])?.toString(),
        createdAt: (json['createdAt'] ?? json['created_at'])?.toString(),
      );

  RunflareUser copyWith({String? fullName}) => RunflareUser(
        id: id,
        email: email,
        fullName: fullName ?? this.fullName,
        role: role,
        accountId: accountId,
        createdAt: createdAt,
      );
}

class Session {
  const Session({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.user,
    this.tokenType = 'Bearer',
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final String tokenType;
  final RunflareUser user;

  factory Session.fromJson(Map<String, dynamic> json) => Session(
        accessToken: (json['accessToken'] ?? json['access_token'] ?? '').toString(),
        refreshToken: (json['refreshToken'] ?? json['refresh_token'] ?? '').toString(),
        expiresIn: _intValue(json['expiresIn'] ?? json['expires_in'], fallback: 900),
        tokenType: (json['tokenType'] ?? json['token_type'] ?? 'Bearer').toString(),
        user: RunflareUser.fromJson(
          (json['user'] as Map?)?.cast<String, dynamic>() ?? const {},
        ),
      );

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresIn': expiresIn,
        'tokenType': tokenType,
        'user': {
          'id': user.id,
          'email': user.email,
          'fullName': user.fullName,
          'role': user.role,
          'accountId': user.accountId,
          'createdAt': user.createdAt,
        },
      };

  Session copyWith({RunflareUser? user}) => Session(
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresIn: expiresIn,
        tokenType: tokenType,
        user: user ?? this.user,
      );
}

dynamic _redactRunflareLogValue(dynamic value) {
  const sensitiveKeys = {
    'password',
    'accessToken',
    'access_token',
    'refreshToken',
    'refresh_token',
    'token',
    'authorization',
    'secret',
    'apiKey',
    'api_key',
  };
  if (value is Map) {
    return value.map((key, item) {
      final name = key.toString();
      return MapEntry(
        name,
        sensitiveKeys.contains(name) ? '[REDACTED]' : _redactRunflareLogValue(item),
      );
    });
  }
  if (value is List) return value.map(_redactRunflareLogValue).toList();
  return value;
}

String _runflareLogBody(String body) {
  if (body.isEmpty) return '<empty>';
  dynamic decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return body.length > 2000 ? '${body.substring(0, 2000)}…' : body;
  }
  final safe = jsonEncode(_redactRunflareLogValue(decoded));
  return safe.length > 2000 ? '${safe.substring(0, 2000)}…' : safe;
}

int _intValue(dynamic value, {required int fallback}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

enum AuthChangeEvent {
  initialSession,
  signedIn,
  signedOut,
  tokenRefreshed,
  userUpdated,
}

class AuthState {
  const AuthState(this.event, this.session);
  final AuthChangeEvent event;
  final Session? session;
}

class AuthResponse {
  const AuthResponse({this.session, this.user});
  final Session? session;
  final RunflareUser? user;
}

enum RealtimeEvent { all, insert, update, delete }

enum RealtimeFilterType { eq }

class RealtimeFilter {
  const RealtimeFilter({
    required this.type,
    required this.column,
    required this.value,
  });
  final RealtimeFilterType type;
  final String column;
  final dynamic value;
}

class RealtimePayload {
  const RealtimePayload({
    required this.newRecord,
    required this.oldRecord,
  });
  final Map<String, dynamic> newRecord;
  final Map<String, dynamic> oldRecord;
}

typedef RealtimeCallback = void Function(RealtimePayload payload);

class RunflareClient {
  RunflareClient._() {
    auth = RunflareAuth(this);
  }

  static final RunflareClient instance = RunflareClient._();
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _sessionKey = 'trust_money.runflare.session.v1';

  final http.Client _http = http.Client();
  late final RunflareAuth auth;
  final Set<RunflareRealtimeChannel> _channels = {};
  WebSocketChannel? _realtimeSocket;
  StreamSubscription<dynamic>? _realtimeSocketSubscription;
  Timer? _realtimeReconnectTimer;
  bool _realtimeConnecting = false;
  int _realtimeLastSequence = 0;
  Duration _realtimeRetryDelay = const Duration(seconds: 1);
  Session? _session;
  bool _initialized = false;

  Session? get currentSession => _session;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    final raw = await _storage.read(key: _sessionKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final saved = Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        if (saved.accessToken.isEmpty || saved.refreshToken.isEmpty) {
          await _clearSession();
        } else {
          _session = saved;
          try {
            final identity = await _request('GET', '/auth/me');
            final userJson = (identity['user'] as Map).cast<String, dynamic>();
            _session = saved.copyWith(user: RunflareUser.fromJson(userJson));
            await _persistSession();
          } on RunflareApiException catch (e) {
            if (e.statusCode == 401) {
              await auth.refreshSession();
            } else if (e.statusCode != null && e.statusCode! < 500) {
              await _clearSession();
            }
            // Keep the stored session for network/temporary server failures.
          }
        }
      } catch (_) {
        await _clearSession();
      }
    }
    auth.emit(AuthChangeEvent.initialSession);
  }

  RunflareQueryBuilder from(String table) => RunflareQueryBuilder(this, table);

  Future<dynamic> rpc(
    String function, {
    Map<String, dynamic> params = const {},
  }) =>
      _rpc(function, params);

  RunflareRealtimeChannel channel(String name) {
    final channel = RunflareRealtimeChannel(this, name);
    _channels.add(channel);
    return channel;
  }

  Future<void> removeChannel(RunflareRealtimeChannel channel) async {
    await channel.unsubscribe();
    _channels.remove(channel);
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authenticated = true,
    String? idempotencyKey,
    bool retryUnauthorized = true,
  }) async {
    final uri = Uri.parse('${runflareApiUrl.replaceFirst(RegExp(r'/+$'), '')}$path')
        .replace(queryParameters: query);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (authenticated && _session != null)
        'Authorization': 'Bearer ${_session!.accessToken}',
      if (idempotencyKey != null && idempotencyKey.isNotEmpty)
        'Idempotency-Key': idempotencyKey,
    };
    http.Response response;
    try {
      final request = http.Request(method, uri)..headers.addAll(headers);
      debugPrint(
        '[Runflare][REQUEST] $method $uri'
        ' | body: ${body == null ? '<empty>' : _runflareLogBody(jsonEncode(body))}',
      );
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _http.send(request).timeout(const Duration(seconds: 25));
      response = await http.Response.fromStream(streamed);
      debugPrint(
        '[Runflare][RESPONSE ${response.statusCode}] $method $uri'
        ' | body: ${_runflareLogBody(response.body)}',
      );
    } on TimeoutException {
      debugPrint('[Runflare][REQUEST FAILED] $method $uri | timeout after 25s');
      throw const RunflareApiException('The API request timed out.');
    } on http.ClientException catch (e) {
      // Browser fetch/CORS/network failures do not expose an HTTP response.
      // Never log Authorization headers or request bodies.
      debugPrint('[Runflare][REQUEST FAILED] $method $uri | ${e.message}');
      throw RunflareApiException('Could not connect to Runflare API: ${e.message}');
    }

    if (response.statusCode == 401 &&
        authenticated &&
        retryUnauthorized &&
        _session != null &&
        path != '/auth/refresh') {
      final refreshed = await auth.refreshSession(emitEvent: true);
      if (refreshed != null) {
        return _request(
          method,
          path,
          body: body,
          query: query,
          authenticated: authenticated,
          idempotencyKey: idempotencyKey,
          retryUnauthorized: false,
        );
      }
    }

    if (response.statusCode == 204 || response.body.isEmpty) return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      decoded = response.body;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded is Map ? decoded['detail'] : null;
      final message = detail?.toString() ?? 'HTTP ${response.statusCode}';
      final responseBody = response.body.length > 2000
          ? '${response.body.substring(0, 2000)}…'
          : response.body;
      debugPrint(
        '[Runflare][HTTP ${response.statusCode}] $method $uri'
        ' | response: $responseBody',
      );
      throw RunflareApiException(
        message,
        statusCode: response.statusCode,
        code: response.statusCode.toString(),
        details: response.body,
      );
    }
    return decoded;
  }

  Future<void> _persistSession() async {
    final current = _session;
    if (current == null) {
      await _storage.delete(key: _sessionKey);
    } else {
      await _storage.write(key: _sessionKey, value: jsonEncode(current.toJson()));
    }
  }

  Future<void> _clearSession() async {
    _session = null;
    _stopRealtimeConnection();
    await _storage.delete(key: _sessionKey);
  }

  Future<void> _setSession(Session? value, AuthChangeEvent event) async {
    final hadSession = _session != null;
    _session = value;
    if (value == null) _stopRealtimeConnection();
    await _persistSession();
    auth.emit(event);
    if (!hadSession && value != null) _ensureRealtimeConnection();
  }

  bool get _hasWebSocketSubscriptions => _channels.any(
        (channel) => channel._started && channel._usesWebSocket,
      );

  void _channelStarted(RunflareRealtimeChannel channel) {
    if (channel._usesWebSocket) _ensureRealtimeConnection();
  }

  void _channelStopped(RunflareRealtimeChannel channel) {
    if (!_hasWebSocketSubscriptions) _stopRealtimeConnection();
  }

  Future<void> _ensureRealtimeConnection() async {
    if (_session == null || !_hasWebSocketSubscriptions ||
        _realtimeSocket != null || _realtimeConnecting) return;
    _realtimeConnecting = true;
    try {
      final ticketResponse = await _request('POST', '/ws/ticket');
      final ticket = ticketResponse is Map ? ticketResponse['ticket']?.toString() : null;
      if (ticket == null || ticket.isEmpty || _session == null) {
        throw const RunflareApiException('Could not obtain a WebSocket ticket.');
      }
      final base = Uri.parse(runflareApiUrl);
      final basePath = base.path.replaceFirst(RegExp(r'/+

  Future<dynamic> _rpc(String function, Map<String, dynamic> params) async {
    switch (function) {
      case 'check_and_increment_rate_limit':
        final result = await _request(
          'POST',
          '/auth/rate-limit',
          authenticated: false,
          body: params,
        );
        return result is Map ? result['allowed'] == true : result == true;

      case 'get_account_summary':
        final account = (await _request('GET', '/account') as Map)
            .cast<String, dynamic>();
        return {
          'balance': account['balance'],
          'equity': account['equity'],
          'used_margin': account['margin'],
          'free_margin': account['freeMargin'],
          'margin_level': account['marginLevel'],
          'floating_pnl': account['floatingProfit'],
          'liquidated': _isLiquidated(account['status']),
        };

      case 'get_orders':
        return _loadOrders();

      case 'place_order':
        final clientId = params['p_client_request_id']?.toString();
        try {
          final result = (await _request(
            'POST',
            '/orders',
            idempotencyKey: clientId,
            body: {
              'symbol': params['p_symbol'],
              'side': params['p_side'],
              'type': params['p_order_type'],
              'volume': params['p_size']?.toString(),
              'price': params['p_pending_price']?.toString(),
              'takeProfit': params['p_take_profit']?.toString(),
              'stopLoss': params['p_stop_loss']?.toString(),
              'comment': '',
            },
          ) as Map).cast<String, dynamic>();
          if (result['position'] is Map) {
            return _positionAsOrder(
              (result['position'] as Map).cast<String, dynamic>(),
            );
          }
          if (result['order'] is Map) {
            return _pendingOrderAsOrder(
              (result['order'] as Map).cast<String, dynamic>(),
            );
          }
          throw const RunflareApiException('The trading engine returned no order.');
        } on RunflareApiException catch (e) {
          final reason = _rejectReason(e.message);
          if (reason != null) {
            return {'status': 'rejected', 'reject_reason': reason};
          }
          rethrow;
        }

      case 'close_order':
        final id = params['p_order_id']?.toString() ?? '';
        final positions = await _request('GET', '/positions') as List;
        if (positions.any((x) => (x as Map)['id']?.toString() == id)) {
          await _request(
            'POST',
            '/positions/$id/close',
            body: const {},
            idempotencyKey: params['p_client_request_id']?.toString(),
          );
        } else {
          await _request('DELETE', '/orders/$id');
        }
        return {'success': true};

      case 'cancel_order':
        final id = params['p_id']?.toString() ?? '';
        await _request('DELETE', '/orders/$id');
        return {'success': true};

      case 'edit_order':
        final id = params['p_order_id']?.toString() ?? '';
        final positions = await _request('GET', '/positions') as List;
        final isPosition =
            positions.any((x) => (x as Map)['id']?.toString() == id);
        final body = {
          'takeProfit': params['p_take_profit'],
          'stopLoss': params['p_stop_loss'],
        };
        if (isPosition) {
          await _request('PATCH', '/positions/$id', body: body);
        } else {
          await _request('PATCH', '/orders/$id', body: body);
        }
        return {'success': true};

      case 'mark_ticket_messages_read':
        final ticketId = params['p_ticket_id']?.toString() ?? '';
        return _request('POST', '/tickets/$ticketId/messages/read', body: const {});

      default:
        throw RunflareApiException('Unsupported RPC: $function');
    }
  }

  bool _isLiquidated(dynamic status) =>
      status?.toString().toLowerCase() == 'liquidated';

  String? _rejectReason(String message) {
    final text = message.toLowerCase();
    if (text.contains('insufficient_margin')) return 'insufficient_margin';
    if (text.contains('insufficient_commission')) return 'insufficient_commission';
    return null;
  }

  Future<List<Map<String, dynamic>>> _loadOrders() async {
    final results = await Future.wait([
      _request('GET', '/orders'),
      _request('GET', '/positions'),
      _request('GET', '/history', query: {'limit': '500'}),
    ]);
    final pending = results[0] as List? ?? const [];
    final positions = results[1] as List? ?? const [];
    final history = results[2] as List? ?? const [];
    return [
      for (final item in positions)
        _positionAsOrder((item as Map).cast<String, dynamic>()),
      for (final item in pending)
        _pendingOrderAsOrder((item as Map).cast<String, dynamic>()),
      for (final item in history)
        _closedTradeAsOrder((item as Map).cast<String, dynamic>()),
    ];
  }

  Map<String, dynamic> _positionAsOrder(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': auth.currentUser?.id ?? '',
        'symbol': item['symbol'],
        'side': item['side'],
        'order_type': 'market',
        'size': item['volume'],
        'entry_price': item['openPrice'],
        'pending_price': null,
        'closed_price': null,
        'take_profit': item['takeProfit'],
        'stop_loss': item['stopLoss'],
        'status': 'open',
        'pnl': item['profit'],
        'commission': item['commissionRemaining'] ?? 0,
        'leverage': item['leverage'] ?? 300,
        'margin': item['margin'] ?? 0,
        'created_at': item['openTime'],
        'closed_at': null,
      };

  Map<String, dynamic> _pendingOrderAsOrder(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': auth.currentUser?.id ?? '',
        'symbol': item['symbol'],
        'side': item['side'],
        'order_type': item['type'],
        'size': item['volume'],
        'entry_price': null,
        'pending_price': item['price'],
        'closed_price': null,
        'take_profit': item['takeProfit'],
        'stop_loss': item['stopLoss'],
        'status': 'pending',
        'pnl': null,
        'commission': item['estimatedCommission'] ?? 0,
        'leverage': 300,
        'margin': item['margin'] ?? 0,
        'created_at': item['createdAt'],
        'closed_at': null,
      };

  Map<String, dynamic> _closedTradeAsOrder(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': auth.currentUser?.id ?? '',
        'symbol': item['symbol'],
        'side': item['side'],
        'order_type': 'market',
        'size': item['volume'],
        'entry_price': item['openPrice'],
        'pending_price': null,
        'closed_price': item['closePrice'],
        'take_profit': null,
        'stop_loss': null,
        'status': 'closed',
        'pnl': item['profit'],
        'commission': item['commission'] ?? 0,
        'leverage': 300,
        'margin': 0,
        'created_at': item['closeTime'],
        'closed_at': item['closeTime'],
      };

  Future<dynamic> _executeQuery(RunflareQueryBuilder query) async {
    switch (query.table) {
      case 'profiles':
        if (query.action == _QueryAction.select) {
          final row = _mapOf(await _request('GET', '/profile'));
          final normalized = {
            ...row,
            'full_name': row['full_name'] ?? row['fullName'],
            'created_at': row['created_at'] ?? row['createdAt'],
            'user_id': row['user_id'] ?? row['userId'],
          };
          final result = _applyFilters([normalized], query);
          return query.singleRow ? _single(result) : result;
        }
        if (query.action == _QueryAction.update) {
          final updated = await _request(
            'PATCH',
            '/profile',
            body: _profileUpdateBody(query.values),
          );
          return query.selectAfterWrite ? updated : null;
        }
        break;

      case 'instruments':
        final raw = await _request('GET', '/instruments') as List? ?? const [];
        final rows = raw.map((item) {
          final map = (item as Map).cast<String, dynamic>();
          return {
            'symbol': map['symbol'],
            'contract_size': map['contractSize'],
            'min_size': map['minVolume'],
            'max_size': map['maxVolume'],
            'step_size': map['volumeStep'],
          };
        }).toList();
        return _finishRows(rows, query);

      case 'wallets':
        final data = (await _request('GET', '/wallets') as Map)
            .cast<String, dynamic>();
        final wallets = (data['wallets'] as List? ?? const [])
            .map((x) => (x as Map).cast<String, dynamic>())
            .map((row) => {
                  ...row,
                  'wallet_address': row['wallet_address'] ?? row['walletAddress'],
                  'image_url': row['image_url'] ?? row['imageUrl'],
                  'is_active': row['is_active'] ?? row['isActive'],
                  'display_order': row['display_order'] ?? row['displayOrder'],
                })
            .toList();
        return _finishRows(wallets, query);

      case 'transactions':
        if (query.action == _QueryAction.insert) {
          await _insertTransaction(query.values);
          return null;
        }
        final data = (await _request('GET', '/transactions') as Map)
            .cast<String, dynamic>();
        final rows = (data['transactions'] as List? ?? const [])
            .map((x) => _transactionRecord(
                  (x as Map).cast<String, dynamic>(),
                ))
            .toList();
        return _finishRows(rows, query);

      case 'tickets':
        if (query.action == _QueryAction.insert) {
          final result = _mapOf(await _request(
            'POST',
            '/tickets',
            body: {
              'subject': query.values['subject'],
              'category': query.values['category'],
              'message': query.values['message'],
            },
          ));
          final row = _ticketRecord(result);
          if (!query.selectAfterWrite) return null;
          return query.singleRow ? {'id': row['id']} : [row];
        }
        if (query.action == _QueryAction.select) {
          final data = (await _request('GET', '/tickets') as Map)
              .cast<String, dynamic>();
          final tickets = (data['tickets'] as List? ?? const [])
              .map((x) => (x as Map).cast<String, dynamic>())
              .toList();
          // Fetch all user messages once; avoid one request per ticket.
          final messageData = (await _request('GET', '/ticket-messages') as Map)
              .cast<String, dynamic>();
          final messagesByTicket = <String, List<Map<String, dynamic>>>{};
          for (final raw in (messageData['messages'] as List? ?? const [])) {
            final message = _ticketMessageAsSupabase(
              (raw as Map).cast<String, dynamic>(),
            );
            final ticketId = message['ticket_id']?.toString() ?? '';
            if (ticketId.isEmpty) continue;
            messagesByTicket.putIfAbsent(ticketId, () => []).add(message);
          }
          final rows = <Map<String, dynamic>>[
            for (final ticket in tickets)
              {
                ..._ticketRecord(ticket),
                'ticket_messages':
                    messagesByTicket[ticket['id']?.toString() ?? ''] ?? const [],
              },
          ];
          return _finishRows(rows, query);
        }
        break;

      case 'ticket_messages':
        if (query.action == _QueryAction.insert) {
          final ticketId = query.values['ticket_id']?.toString() ?? '';
          final message = query.values['message']?.toString() ?? '';
          await _request(
            'POST',
            '/tickets/$ticketId/messages',
            body: {'message': message},
          );
          return null;
        }
        if (query.action == _QueryAction.select) {
          final ticketId = query.filterValue('ticket_id')?.toString();
          List<Map<String, dynamic>> rows;
          if (ticketId != null && ticketId.isNotEmpty) {
            rows = await _loadTicketMessages(ticketId);
          } else {
            final messageData = (await _request('GET', '/ticket-messages') as Map)
                .cast<String, dynamic>();
            rows = (messageData['messages'] as List? ?? const [])
                .map((item) => _ticketMessageAsSupabase(
                      (item as Map).cast<String, dynamic>(),
                    ))
                .toList();
          }
          return _finishRows(rows, query);
        }
        break;
    }
    throw RunflareApiException(
      'Unsupported data operation: ${query.action.name} on ${query.table}',
    );
  }

  Map<String, dynamic> _profileUpdateBody(Map<String, dynamic> values) {
    if (values.containsKey('full_name')) {
      return {'full_name': values['full_name']};
    }
    throw const RunflareApiException('Unsupported profile fields.');
  }

  Future<void> _insertTransaction(Map<String, dynamic> values) async {
    final type = values['type']?.toString();
    final walletId = values['wallet_id']?.toString();
    if (walletId == null || walletId.isEmpty) {
      throw const RunflareApiException('A wallet must be selected.');
    }
    final isDeposit = type == 'deposit';
    await _request(
      'POST',
      isDeposit ? '/transactions/deposit' : '/transactions/withdrawal',
      body: {
        'wallet_id': walletId,
        'amount': values['amount']?.toString(),
        if (!isDeposit)
          'destination_address': values['destination_address'],
      },
    );
  }

  Map<String, dynamic> _transactionRecord(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': item['userId'],
        'type': item['type'] == 'withdrawal' ? 'withdraw' : item['type'],
        'amount': item['amount'],
        'currency': item['walletCurrency'],
        'network': item['walletNetwork'],
        'status': item['status'],
        'destination_address': item['destinationAddress'],
        'deposit_wallet_address': item['walletAddress'],
        'tx_hash': item['txHash'],
        'description': item['walletName'],
        'admin_note': null,
        'created_at': item['createdAt'],
        'updated_at': item['updatedAt'],
        'balance_at_request': null,
      };

  Map<String, dynamic> _ticketRecord(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': item['userId'],
        'user_email': item['userEmail'],
        'subject': item['subject'],
        'category': item['category'],
        'status': item['status'],
        'priority': item['priority'],
        'created_at': item['createdAt'],
        'updated_at': item['updatedAt'],
        'closed_at': item['closedAt'],
        'closed_by': item['closedBy'],
      };

  Future<List<Map<String, dynamic>>> _loadTicketMessages(String ticketId) async {
    final data = (await _request('GET', '/tickets/$ticketId/messages') as Map)
        .cast<String, dynamic>();
    return (data['messages'] as List? ?? const [])
        .map((x) => _ticketMessageAsSupabase(
              (x as Map).cast<String, dynamic>(),
            ))
        .toList();
  }

  Map<String, dynamic> _ticketMessageAsSupabase(
    Map<String, dynamic> item,
  ) =>
      {
        'id': item['id'],
        'ticket_id': item['ticketId'],
        'sender_id': item['senderId'],
        'sender_role': item['senderRole'],
        'message': item['message'],
        'created_at': item['createdAt'],
        'read_at': item['readAt'],
      };

  dynamic _finishRows(List<Map<String, dynamic>> rows, RunflareQueryBuilder query) {
    final filtered = _applyFilters(rows, query);
    if (query.orders.isNotEmpty) {
      for (final order in query.orders.reversed) {
        filtered.sort((a, b) {
          final left = a[order.column];
          final right = b[order.column];
          final compare = _compareValues(left, right);
          return order.ascending ? compare : -compare;
        });
      }
    }
    return query.singleRow ? _single(filtered) : filtered;
  }

  static const Map<String, String> _apiFieldAliases = {
    'full_name': 'fullName',
    'created_at': 'createdAt',
    'updated_at': 'updatedAt',
    'closed_at': 'closedAt',
    'closed_by': 'closedBy',
    'user_id': 'userId',
    'ticket_id': 'ticketId',
    'sender_id': 'senderId',
    'sender_role': 'senderRole',
    'read_at': 'readAt',
    'tx_hash': 'txHash',
    'wallet_id': 'walletId',
    'wallet_name': 'walletName',
    'wallet_currency': 'walletCurrency',
    'wallet_network': 'walletNetwork',
    'wallet_address': 'walletAddress',
    'destination_address': 'destinationAddress',
    'display_order': 'displayOrder',
    'is_active': 'isActive',
  };

  dynamic _fieldValue(Map<String, dynamic> row, String field) {
    if (row.containsKey(field)) return row[field];
    final alias = _apiFieldAliases[field];
    if (alias != null && row.containsKey(alias)) return row[alias];
    for (final entry in _apiFieldAliases.entries) {
      if (entry.value == field && row.containsKey(entry.key)) {
        return row[entry.key];
      }
    }
    return null;
  }

  List<Map<String, dynamic>> _applyFilters(
    List<Map<String, dynamic>> rows,
    RunflareQueryBuilder query,
  ) {
    return rows.where((row) {
      for (final filter in query.filters) {
        final actual = _fieldValue(row, filter.column);
        if (filter.isNullCheck) {
          if (actual != null) return false;
        } else if (actual?.toString() != filter.value?.toString()) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  int _compareValues(dynamic a, dynamic b) {
    if (a == null && b == null) return 0;
    if (a == null) return -1;
    if (b == null) return 1;
    final leftDate = DateTime.tryParse(a.toString());
    final rightDate = DateTime.tryParse(b.toString());
    if (leftDate != null && rightDate != null) return leftDate.compareTo(rightDate);
    if (a is num && b is num) return a.compareTo(b);
    return a.toString().compareTo(b.toString());
  }

  Map<String, dynamic> _mapOf(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.cast<String, dynamic>();
    throw const RunflareApiException('The API returned an invalid object.');
  }

  dynamic _single(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) throw const RunflareApiException('No rows returned.');
    if (rows.length > 1) throw const RunflareApiException('Multiple rows returned.');
    return rows.single;
  }

  Future<List<Map<String, dynamic>>> _snapshot(String table, RealtimeFilter? filter) async {
    switch (table) {
      case 'orders':
        var rows = await _loadOrders();
        if (filter != null) {
          rows = rows.where((r) => r[filter.column]?.toString() == filter.value.toString()).toList();
        }
        return rows;
      case 'profiles':
        final row = _mapOf(await _request('GET', '/profile'));
        return [row];
      case 'ticket_messages':
        if (filter?.column == 'ticket_id') {
          return _loadTicketMessages(filter!.value.toString());
        }
        final data = (await _request('GET', '/ticket-messages') as Map)
            .cast<String, dynamic>();
        return (data['messages'] as List? ?? const [])
            .map((item) => _ticketMessageAsSupabase(
                  (item as Map).cast<String, dynamic>(),
                ))
            .toList();
      default:
        return const [];
    }
  }

  Future<void> close() async {
    for (final channel in _channels.toList()) {
      await channel.unsubscribe();
    }
    _stopRealtimeConnection();
    _http.close();
    await auth.dispose();
  }
}

class RunflareAuth {
  RunflareAuth(this._client);

  final RunflareClient _client;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();

  Session? get currentSession => _client._session;
  RunflareUser? get currentUser => _client._session?.user;
  Stream<AuthState> get onAuthStateChange => _controller.stream;

  void emit(AuthChangeEvent event) {
    if (!_controller.isClosed) {
      _controller.add(AuthState(event, currentSession));
    }
  }

  Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  }) async {
    try {
      final data = await _client._request(
        'POST',
        '/auth/login',
        authenticated: false,
        body: {'email': email, 'password': password},
      );
      final session = Session.fromJson(_client._mapOf(data));
      await _client._setSession(session, AuthChangeEvent.signedIn);
      return AuthResponse(session: session, user: session.user);
    } on RunflareApiException catch (e) {
      throw AuthException(e.message, statusCode: e.statusCode, code: e.code);
    }
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    Map<String, dynamic>? data,
  }) async {
    try {
      final dataResponse = await _client._request(
        'POST',
        '/auth/register',
        authenticated: false,
        body: {
          'email': email,
          'password': password,
          'fullName': data?['full_name']?.toString() ?? '',
        },
      );
      final session = Session.fromJson(_client._mapOf(dataResponse));
      await _client._setSession(session, AuthChangeEvent.signedIn);
      return AuthResponse(session: session, user: session.user);
    } on RunflareApiException catch (e) {
      throw AuthException(e.message, statusCode: e.statusCode, code: e.code);
    }
  }

  Future<AuthResponse?> refreshSession({bool emitEvent = false}) async {
    final current = _client._session;
    if (current == null || current.refreshToken.isEmpty) {
      await _client._clearSession();
      return null;
    }
    try {
      final response = await _client._request(
        'POST',
        '/auth/refresh',
        authenticated: false,
        retryUnauthorized: false,
        body: {'refreshToken': current.refreshToken},
      );
      final session = Session.fromJson(_client._mapOf(response));
      await _client._setSession(
        session,
        emitEvent ? AuthChangeEvent.tokenRefreshed : AuthChangeEvent.initialSession,
      );
      return AuthResponse(session: session, user: session.user);
    } on RunflareApiException {
      await _client._clearSession();
      if (emitEvent) emit(AuthChangeEvent.signedOut);
      return null;
    }
  }

  Future<void> signOut() async {
    final current = _client._session;
    if (current != null) {
      try {
        await _client._request(
          'POST',
          '/auth/logout',
          authenticated: false,
          body: {'refreshToken': current.refreshToken},
        );
      } catch (_) {
        // Local sign-out must still succeed when the service is unreachable.
      }
    }
    await _client._setSession(null, AuthChangeEvent.signedOut);
  }

  Future<AuthResponse> updateUser(UserAttributes attributes) async {
    final name = attributes.data?['full_name']?.toString();
    if (name == null || name.trim().isEmpty) {
      throw const AuthException('invalid_full_name');
    }
    try {
      final result = await _client._request(
        'PATCH',
        '/profile',
        body: {'full_name': name.trim()},
      );
      final profile = _client._mapOf(result);
      final current = _client._session;
      if (current == null) throw const AuthException('unauthorized');
      final updatedUser = current.user.copyWith(
        fullName: profile['full_name']?.toString() ?? name.trim(),
      );
      final updated = current.copyWith(user: updatedUser);
      await _client._setSession(updated, AuthChangeEvent.userUpdated);
      return AuthResponse(session: updated, user: updatedUser);
    } on RunflareApiException catch (e) {
      throw AuthException(e.message, statusCode: e.statusCode, code: e.code);
    }
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}

class RunflareQueryBuilder implements Future<dynamic> {
  RunflareQueryBuilder(this._client, this.table);

  final RunflareClient _client;
  final String table;
  _QueryAction action = _QueryAction.select;
  String? columns;
  final Map<String, dynamic> values = {};
  final List<_QueryFilter> filters = [];
  final List<_QueryOrder> orders = [];
  bool singleRow = false;
  bool selectAfterWrite = false;

  RunflareQueryBuilder select([String? columns]) {
    this.columns = columns;
    if (action != _QueryAction.select) selectAfterWrite = true;
    return this;
  }

  RunflareQueryBuilder eq(String column, dynamic value) {
    filters.add(_QueryFilter(column, value, false));
    return this;
  }

  RunflareQueryBuilder isFilter(String column, dynamic value) {
    filters.add(_QueryFilter(column, value, value == null));
    return this;
  }

  RunflareQueryBuilder order(String column, {bool ascending = true}) {
    orders.add(_QueryOrder(column, ascending));
    return this;
  }

  RunflareQueryBuilder single() {
    singleRow = true;
    return this;
  }

  RunflareQueryBuilder insert(Map<String, dynamic> values) {
    action = _QueryAction.insert;
    this.values
      ..clear()
      ..addAll(values);
    return this;
  }

  RunflareQueryBuilder update(Map<String, dynamic> values) {
    action = _QueryAction.update;
    this.values
      ..clear()
      ..addAll(values);
    return this;
  }

  RunflareQueryBuilder delete() {
    action = _QueryAction.delete;
    return this;
  }

  dynamic filterValue(String column) {
    for (final filter in filters) {
      if (filter.column == column) return filter.value;
    }
    return null;
  }

  Future<dynamic> asFuture() => _client._executeQuery(this);

  @override
  Stream<dynamic> asStream() => asFuture().asStream();

  @override
  Future<dynamic> catchError(
    Function onError, {
    bool Function(Object error)? test,
  }) =>
      asFuture().catchError(onError, test: test);

  @override
  Future<R> then<R>(
    FutureOr<R> Function(dynamic value) onValue, {
    Function? onError,
  }) =>
      asFuture().then<R>(onValue, onError: onError);

  @override
  Future<dynamic> timeout(
    Duration timeLimit, {
    FutureOr<dynamic> Function()? onTimeout,
  }) =>
      asFuture().timeout(timeLimit, onTimeout: onTimeout);

  @override
  Future<dynamic> whenComplete(FutureOr<void> Function() action) =>
      asFuture().whenComplete(action);
}

enum _QueryAction { select, insert, update, delete }

extension on _QueryAction {
  String get name => switch (this) {
        _QueryAction.select => 'select',
        _QueryAction.insert => 'insert',
        _QueryAction.update => 'update',
        _QueryAction.delete => 'delete',
      };
}

class _QueryFilter {
  const _QueryFilter(this.column, this.value, this.isNullCheck);
  final String column;
  final dynamic value;
  final bool isNullCheck;
}

class _QueryOrder {
  const _QueryOrder(this.column, this.ascending);
  final String column;
  final bool ascending;
}

class RunflareRealtimeChannel {
  RunflareRealtimeChannel(this._client, this.name);

  final RunflareClient _client;
  final String name;
  final List<_RealtimeSubscription> _subscriptions = [];
  Timer? _timer;
  bool _polling = false;
  bool _started = false;

  bool get _usesWebSocket => _subscriptions.any((s) =>
      s.table == 'orders' || s.table == 'profiles');

  RunflareRealtimeChannel onTableChanges({
    required RealtimeEvent event,
    required String schema,
    required String table,
    RealtimeFilter? filter,
    required RealtimeCallback callback,
  }) {
    _subscriptions.add(_RealtimeSubscription(
      event: event, table: table, filter: filter, callback: callback,
    ));
    return this;
  }

  RunflareRealtimeChannel subscribe() {
    if (_started) return this;
    _started = true;
    if (_usesWebSocket) _client._channelStarted(this);
    // Backend WS currently carries account/trading events, not ticket messages.
    if (_subscriptions.any((s) => s.table == 'ticket_messages')) {
      unawaited(_poll(initial: true));
      _timer = Timer.periodic(const Duration(seconds: 10), (_) => unawaited(_poll()));
    }
    return this;
  }

  void _dispatchWebSocketEvent(Map<String, dynamic> event) {
    final type = event['type']?.toString() ?? '';
    for (final s in _subscriptions) {
      if (s.table == 'profiles') {
        if (type != 'ReceiveAccount' ||
            (s.event != RealtimeEvent.all && s.event != RealtimeEvent.update)) continue;
        final account = event['account'];
        if (account is! Map) continue;
        final data = account.cast<String, dynamic>();
        s.callback(RealtimePayload(
          newRecord: {
            'id': _client.auth.currentUser?.id,
            'balance': data['balance'],
            'liquidated': data['status']?.toString().toUpperCase() == 'LIQUIDATED',
            'equity': data['equity'],
            'used_margin': data['margin'],
            'free_margin': data['freeMargin'],
            'margin_level': data['marginLevel'],
          },
          oldRecord: const {},
        ));
      } else if (s.table == 'orders' && type != 'ReceiveAccount') {
        final payload = event['payload'] is Map
            ? (event['payload'] as Map).cast<String, dynamic>()
            : <String, dynamic>{};
        s.callback(RealtimePayload(
          newRecord: {
            ...payload,
            'id': event['aggregate_id'],
            'event_type': type,
            'sequence': event['sequence'],
          },
          oldRecord: const {},
        ));
      }
    }
  }

  Future<void> _poll({bool initial = false}) async {
    if (_polling || _subscriptions.isEmpty || _client.auth.currentSession == null) return;
    _polling = true;
    try {
      for (final s in _subscriptions) {
        if (s.table != 'ticket_messages' || _client.auth.currentSession == null) continue;
        final rows = await _client._snapshot(s.table, s.filter);
        final current = <String, Map<String, dynamic>>{
          for (final row in rows) if (row['id'] != null) row['id'].toString(): row,
        };
        if (!s.hasSnapshot || initial) {
          s.snapshot = current;
          s.hasSnapshot = true;
          continue;
        }
        for (final entry in current.entries) {
          final previous = s.snapshot[entry.key];
          if (previous == null &&
              (s.event == RealtimeEvent.all || s.event == RealtimeEvent.insert)) {
            s.callback(RealtimePayload(newRecord: entry.value, oldRecord: const {}));
          } else if (previous != null && !_sameRecord(previous, entry.value) &&
              (s.event == RealtimeEvent.all || s.event == RealtimeEvent.update)) {
            s.callback(RealtimePayload(newRecord: entry.value, oldRecord: previous));
          }
        }
        for (final entry in s.snapshot.entries) {
          if (!current.containsKey(entry.key) &&
              (s.event == RealtimeEvent.all || s.event == RealtimeEvent.delete)) {
            s.callback(RealtimePayload(newRecord: const {}, oldRecord: entry.value));
          }
        }
        s.snapshot = current;
      }
    } catch (_) {
      // Ticket-message polling retries on its next cycle.
    } finally {
      _polling = false;
    }
  }

  bool _sameRecord(Map<String, dynamic> a, Map<String, dynamic> b) =>
      jsonEncode(a) == jsonEncode(b);

  Future<void> unsubscribe() async {
    _timer?.cancel();
    _timer = null;
    _subscriptions.clear();
    _started = false;
    _client._channelStopped(this);
  }
}

typedef RealtimeChannel = RunflareRealtimeChannel;

/// Backwards-compatible name used by the existing data layer. Every operation
/// is sent to the Runflare HTTP API; this is not a Supabase client.
final RunflareClient runflare = RunflareClient.instance;
), '');
      final uri = base.replace(
        scheme: base.scheme == 'https' ? 'wss' : 'ws',
        path: '$basePath/ws/events',
        queryParameters: {'ticket': ticket, 'after': _realtimeLastSequence.toString()},
      );
      final socket = WebSocketChannel.connect(uri);
      await socket.ready.timeout(const Duration(seconds: 10));
      if (_session == null || !_hasWebSocketSubscriptions) {
        await socket.sink.close();
        return;
      }
      _realtimeSocket = socket;
      _realtimeRetryDelay = const Duration(seconds: 1);
      _realtimeSocketSubscription = socket.stream.listen(
        _handleRealtimeMessage,
        onError: (_) => _handleRealtimeDisconnect(socket),
        onDone: () => _handleRealtimeDisconnect(socket),
        cancelOnError: true,
      );
      debugPrint('[Runflare][WS] connected to account event stream');
    } catch (error) {
      debugPrint('[Runflare][WS] connection failed: $error');
      _scheduleRealtimeReconnect();
    } finally {
      _realtimeConnecting = false;
    }
  }

  void _handleRealtimeMessage(dynamic raw) {
    try {
      final decoded = raw is String ? jsonDecode(raw) : jsonDecode(utf8.decode(raw));
      if (decoded is! Map) return;
      final event = decoded.cast<String, dynamic>();
      final sequence = event['sequence'];
      if (sequence is num && sequence > _realtimeLastSequence) {
        _realtimeLastSequence = sequence.toInt();
      }
      for (final channel in _channels.toList()) {
        if (channel._started && channel._usesWebSocket) channel._dispatchWebSocketEvent(event);
      }
    } catch (error) {
      debugPrint('[Runflare][WS] ignored invalid event: $error');
    }
  }

  void _handleRealtimeDisconnect(WebSocketChannel socket) {
    if (!identical(_realtimeSocket, socket)) return;
    _realtimeSocket = null;
    _realtimeSocketSubscription = null;
    debugPrint('[Runflare][WS] account event stream disconnected');
    _scheduleRealtimeReconnect();
  }

  void _scheduleRealtimeReconnect() {
    if (_session == null || !_hasWebSocketSubscriptions) return;
    _realtimeReconnectTimer?.cancel();
    final delay = _realtimeRetryDelay;
    _realtimeRetryDelay = Duration(
      milliseconds: (_realtimeRetryDelay.inMilliseconds * 2).clamp(1000, 15000),
    );
    _realtimeReconnectTimer = Timer(delay, () {
      _realtimeReconnectTimer = null;
      _ensureRealtimeConnection();
    });
  }

  void _stopRealtimeConnection() {
    _realtimeReconnectTimer?.cancel();
    _realtimeReconnectTimer = null;
    final subscription = _realtimeSocketSubscription;
    _realtimeSocketSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    final socket = _realtimeSocket;
    _realtimeSocket = null;
    if (socket != null) unawaited(socket.sink.close());
  }

  Future<dynamic> _rpc(String function, Map<String, dynamic> params) async {
    switch (function) {
      case 'check_and_increment_rate_limit':
        final result = await _request(
          'POST',
          '/auth/rate-limit',
          authenticated: false,
          body: params,
        );
        return result is Map ? result['allowed'] == true : result == true;

      case 'get_account_summary':
        final account = (await _request('GET', '/account') as Map)
            .cast<String, dynamic>();
        return {
          'balance': account['balance'],
          'equity': account['equity'],
          'used_margin': account['margin'],
          'free_margin': account['freeMargin'],
          'margin_level': account['marginLevel'],
          'floating_pnl': account['floatingProfit'],
          'liquidated': _isLiquidated(account['status']),
        };

      case 'get_orders':
        return _loadOrders();

      case 'place_order':
        final clientId = params['p_client_request_id']?.toString();
        try {
          final result = (await _request(
            'POST',
            '/orders',
            idempotencyKey: clientId,
            body: {
              'symbol': params['p_symbol'],
              'side': params['p_side'],
              'type': params['p_order_type'],
              'volume': params['p_size']?.toString(),
              'price': params['p_pending_price']?.toString(),
              'takeProfit': params['p_take_profit']?.toString(),
              'stopLoss': params['p_stop_loss']?.toString(),
              'comment': '',
            },
          ) as Map).cast<String, dynamic>();
          if (result['position'] is Map) {
            return _positionAsOrder(
              (result['position'] as Map).cast<String, dynamic>(),
            );
          }
          if (result['order'] is Map) {
            return _pendingOrderAsOrder(
              (result['order'] as Map).cast<String, dynamic>(),
            );
          }
          throw const RunflareApiException('The trading engine returned no order.');
        } on RunflareApiException catch (e) {
          final reason = _rejectReason(e.message);
          if (reason != null) {
            return {'status': 'rejected', 'reject_reason': reason};
          }
          rethrow;
        }

      case 'close_order':
        final id = params['p_order_id']?.toString() ?? '';
        final positions = await _request('GET', '/positions') as List;
        if (positions.any((x) => (x as Map)['id']?.toString() == id)) {
          await _request(
            'POST',
            '/positions/$id/close',
            body: const {},
            idempotencyKey: params['p_client_request_id']?.toString(),
          );
        } else {
          await _request('DELETE', '/orders/$id');
        }
        return {'success': true};

      case 'cancel_order':
        final id = params['p_id']?.toString() ?? '';
        await _request('DELETE', '/orders/$id');
        return {'success': true};

      case 'edit_order':
        final id = params['p_order_id']?.toString() ?? '';
        final positions = await _request('GET', '/positions') as List;
        final isPosition =
            positions.any((x) => (x as Map)['id']?.toString() == id);
        final body = {
          'takeProfit': params['p_take_profit'],
          'stopLoss': params['p_stop_loss'],
        };
        if (isPosition) {
          await _request('PATCH', '/positions/$id', body: body);
        } else {
          await _request('PATCH', '/orders/$id', body: body);
        }
        return {'success': true};

      case 'mark_ticket_messages_read':
        final ticketId = params['p_ticket_id']?.toString() ?? '';
        return _request('POST', '/tickets/$ticketId/messages/read', body: const {});

      default:
        throw RunflareApiException('Unsupported RPC: $function');
    }
  }

  bool _isLiquidated(dynamic status) =>
      status?.toString().toLowerCase() == 'liquidated';

  String? _rejectReason(String message) {
    final text = message.toLowerCase();
    if (text.contains('insufficient_margin')) return 'insufficient_margin';
    if (text.contains('insufficient_commission')) return 'insufficient_commission';
    return null;
  }

  Future<List<Map<String, dynamic>>> _loadOrders() async {
    final results = await Future.wait([
      _request('GET', '/orders'),
      _request('GET', '/positions'),
      _request('GET', '/history', query: {'limit': '500'}),
    ]);
    final pending = results[0] as List? ?? const [];
    final positions = results[1] as List? ?? const [];
    final history = results[2] as List? ?? const [];
    return [
      for (final item in positions)
        _positionAsOrder((item as Map).cast<String, dynamic>()),
      for (final item in pending)
        _pendingOrderAsOrder((item as Map).cast<String, dynamic>()),
      for (final item in history)
        _closedTradeAsOrder((item as Map).cast<String, dynamic>()),
    ];
  }

  Map<String, dynamic> _positionAsOrder(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': auth.currentUser?.id ?? '',
        'symbol': item['symbol'],
        'side': item['side'],
        'order_type': 'market',
        'size': item['volume'],
        'entry_price': item['openPrice'],
        'pending_price': null,
        'closed_price': null,
        'take_profit': item['takeProfit'],
        'stop_loss': item['stopLoss'],
        'status': 'open',
        'pnl': item['profit'],
        'commission': item['commissionRemaining'] ?? 0,
        'leverage': item['leverage'] ?? 300,
        'margin': item['margin'] ?? 0,
        'created_at': item['openTime'],
        'closed_at': null,
      };

  Map<String, dynamic> _pendingOrderAsOrder(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': auth.currentUser?.id ?? '',
        'symbol': item['symbol'],
        'side': item['side'],
        'order_type': item['type'],
        'size': item['volume'],
        'entry_price': null,
        'pending_price': item['price'],
        'closed_price': null,
        'take_profit': item['takeProfit'],
        'stop_loss': item['stopLoss'],
        'status': 'pending',
        'pnl': null,
        'commission': item['estimatedCommission'] ?? 0,
        'leverage': 300,
        'margin': item['margin'] ?? 0,
        'created_at': item['createdAt'],
        'closed_at': null,
      };

  Map<String, dynamic> _closedTradeAsOrder(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': auth.currentUser?.id ?? '',
        'symbol': item['symbol'],
        'side': item['side'],
        'order_type': 'market',
        'size': item['volume'],
        'entry_price': item['openPrice'],
        'pending_price': null,
        'closed_price': item['closePrice'],
        'take_profit': null,
        'stop_loss': null,
        'status': 'closed',
        'pnl': item['profit'],
        'commission': item['commission'] ?? 0,
        'leverage': 300,
        'margin': 0,
        'created_at': item['closeTime'],
        'closed_at': item['closeTime'],
      };

  Future<dynamic> _executeQuery(RunflareQueryBuilder query) async {
    switch (query.table) {
      case 'profiles':
        if (query.action == _QueryAction.select) {
          final row = _mapOf(await _request('GET', '/profile'));
          final normalized = {
            ...row,
            'full_name': row['full_name'] ?? row['fullName'],
            'created_at': row['created_at'] ?? row['createdAt'],
            'user_id': row['user_id'] ?? row['userId'],
          };
          final result = _applyFilters([normalized], query);
          return query.singleRow ? _single(result) : result;
        }
        if (query.action == _QueryAction.update) {
          final updated = await _request(
            'PATCH',
            '/profile',
            body: _profileUpdateBody(query.values),
          );
          return query.selectAfterWrite ? updated : null;
        }
        break;

      case 'instruments':
        final raw = await _request('GET', '/instruments') as List? ?? const [];
        final rows = raw.map((item) {
          final map = (item as Map).cast<String, dynamic>();
          return {
            'symbol': map['symbol'],
            'contract_size': map['contractSize'],
            'min_size': map['minVolume'],
            'max_size': map['maxVolume'],
            'step_size': map['volumeStep'],
          };
        }).toList();
        return _finishRows(rows, query);

      case 'wallets':
        final data = (await _request('GET', '/wallets') as Map)
            .cast<String, dynamic>();
        final wallets = (data['wallets'] as List? ?? const [])
            .map((x) => (x as Map).cast<String, dynamic>())
            .map((row) => {
                  ...row,
                  'wallet_address': row['wallet_address'] ?? row['walletAddress'],
                  'image_url': row['image_url'] ?? row['imageUrl'],
                  'is_active': row['is_active'] ?? row['isActive'],
                  'display_order': row['display_order'] ?? row['displayOrder'],
                })
            .toList();
        return _finishRows(wallets, query);

      case 'transactions':
        if (query.action == _QueryAction.insert) {
          await _insertTransaction(query.values);
          return null;
        }
        final data = (await _request('GET', '/transactions') as Map)
            .cast<String, dynamic>();
        final rows = (data['transactions'] as List? ?? const [])
            .map((x) => _transactionRecord(
                  (x as Map).cast<String, dynamic>(),
                ))
            .toList();
        return _finishRows(rows, query);

      case 'tickets':
        if (query.action == _QueryAction.insert) {
          final result = _mapOf(await _request(
            'POST',
            '/tickets',
            body: {
              'subject': query.values['subject'],
              'category': query.values['category'],
              'message': query.values['message'],
            },
          ));
          final row = _ticketRecord(result);
          if (!query.selectAfterWrite) return null;
          return query.singleRow ? {'id': row['id']} : [row];
        }
        if (query.action == _QueryAction.select) {
          final data = (await _request('GET', '/tickets') as Map)
              .cast<String, dynamic>();
          final tickets = (data['tickets'] as List? ?? const [])
              .map((x) => (x as Map).cast<String, dynamic>())
              .toList();
          // Fetch all user messages once; avoid one request per ticket.
          final messageData = (await _request('GET', '/ticket-messages') as Map)
              .cast<String, dynamic>();
          final messagesByTicket = <String, List<Map<String, dynamic>>>{};
          for (final raw in (messageData['messages'] as List? ?? const [])) {
            final message = _ticketMessageAsSupabase(
              (raw as Map).cast<String, dynamic>(),
            );
            final ticketId = message['ticket_id']?.toString() ?? '';
            if (ticketId.isEmpty) continue;
            messagesByTicket.putIfAbsent(ticketId, () => []).add(message);
          }
          final rows = <Map<String, dynamic>>[
            for (final ticket in tickets)
              {
                ..._ticketRecord(ticket),
                'ticket_messages':
                    messagesByTicket[ticket['id']?.toString() ?? ''] ?? const [],
              },
          ];
          return _finishRows(rows, query);
        }
        break;

      case 'ticket_messages':
        if (query.action == _QueryAction.insert) {
          final ticketId = query.values['ticket_id']?.toString() ?? '';
          final message = query.values['message']?.toString() ?? '';
          await _request(
            'POST',
            '/tickets/$ticketId/messages',
            body: {'message': message},
          );
          return null;
        }
        if (query.action == _QueryAction.select) {
          final ticketId = query.filterValue('ticket_id')?.toString();
          List<Map<String, dynamic>> rows;
          if (ticketId != null && ticketId.isNotEmpty) {
            rows = await _loadTicketMessages(ticketId);
          } else {
            final messageData = (await _request('GET', '/ticket-messages') as Map)
                .cast<String, dynamic>();
            rows = (messageData['messages'] as List? ?? const [])
                .map((item) => _ticketMessageAsSupabase(
                      (item as Map).cast<String, dynamic>(),
                    ))
                .toList();
          }
          return _finishRows(rows, query);
        }
        break;
    }
    throw RunflareApiException(
      'Unsupported data operation: ${query.action.name} on ${query.table}',
    );
  }

  Map<String, dynamic> _profileUpdateBody(Map<String, dynamic> values) {
    if (values.containsKey('full_name')) {
      return {'full_name': values['full_name']};
    }
    throw const RunflareApiException('Unsupported profile fields.');
  }

  Future<void> _insertTransaction(Map<String, dynamic> values) async {
    final type = values['type']?.toString();
    final walletId = values['wallet_id']?.toString();
    if (walletId == null || walletId.isEmpty) {
      throw const RunflareApiException('A wallet must be selected.');
    }
    final isDeposit = type == 'deposit';
    await _request(
      'POST',
      isDeposit ? '/transactions/deposit' : '/transactions/withdrawal',
      body: {
        'wallet_id': walletId,
        'amount': values['amount']?.toString(),
        if (!isDeposit)
          'destination_address': values['destination_address'],
      },
    );
  }

  Map<String, dynamic> _transactionRecord(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': item['userId'],
        'type': item['type'] == 'withdrawal' ? 'withdraw' : item['type'],
        'amount': item['amount'],
        'currency': item['walletCurrency'],
        'network': item['walletNetwork'],
        'status': item['status'],
        'destination_address': item['destinationAddress'],
        'deposit_wallet_address': item['walletAddress'],
        'tx_hash': item['txHash'],
        'description': item['walletName'],
        'admin_note': null,
        'created_at': item['createdAt'],
        'updated_at': item['updatedAt'],
        'balance_at_request': null,
      };

  Map<String, dynamic> _ticketRecord(Map<String, dynamic> item) => {
        'id': item['id'],
        'user_id': item['userId'],
        'user_email': item['userEmail'],
        'subject': item['subject'],
        'category': item['category'],
        'status': item['status'],
        'priority': item['priority'],
        'created_at': item['createdAt'],
        'updated_at': item['updatedAt'],
        'closed_at': item['closedAt'],
        'closed_by': item['closedBy'],
      };

  Future<List<Map<String, dynamic>>> _loadTicketMessages(String ticketId) async {
    final data = (await _request('GET', '/tickets/$ticketId/messages') as Map)
        .cast<String, dynamic>();
    return (data['messages'] as List? ?? const [])
        .map((x) => _ticketMessageAsSupabase(
              (x as Map).cast<String, dynamic>(),
            ))
        .toList();
  }

  Map<String, dynamic> _ticketMessageAsSupabase(
    Map<String, dynamic> item,
  ) =>
      {
        'id': item['id'],
        'ticket_id': item['ticketId'],
        'sender_id': item['senderId'],
        'sender_role': item['senderRole'],
        'message': item['message'],
        'created_at': item['createdAt'],
        'read_at': item['readAt'],
      };

  dynamic _finishRows(List<Map<String, dynamic>> rows, RunflareQueryBuilder query) {
    final filtered = _applyFilters(rows, query);
    if (query.orders.isNotEmpty) {
      for (final order in query.orders.reversed) {
        filtered.sort((a, b) {
          final left = a[order.column];
          final right = b[order.column];
          final compare = _compareValues(left, right);
          return order.ascending ? compare : -compare;
        });
      }
    }
    return query.singleRow ? _single(filtered) : filtered;
  }

  static const Map<String, String> _apiFieldAliases = {
    'full_name': 'fullName',
    'created_at': 'createdAt',
    'updated_at': 'updatedAt',
    'closed_at': 'closedAt',
    'closed_by': 'closedBy',
    'user_id': 'userId',
    'ticket_id': 'ticketId',
    'sender_id': 'senderId',
    'sender_role': 'senderRole',
    'read_at': 'readAt',
    'tx_hash': 'txHash',
    'wallet_id': 'walletId',
    'wallet_name': 'walletName',
    'wallet_currency': 'walletCurrency',
    'wallet_network': 'walletNetwork',
    'wallet_address': 'walletAddress',
    'destination_address': 'destinationAddress',
    'display_order': 'displayOrder',
    'is_active': 'isActive',
  };

  dynamic _fieldValue(Map<String, dynamic> row, String field) {
    if (row.containsKey(field)) return row[field];
    final alias = _apiFieldAliases[field];
    if (alias != null && row.containsKey(alias)) return row[alias];
    for (final entry in _apiFieldAliases.entries) {
      if (entry.value == field && row.containsKey(entry.key)) {
        return row[entry.key];
      }
    }
    return null;
  }

  List<Map<String, dynamic>> _applyFilters(
    List<Map<String, dynamic>> rows,
    RunflareQueryBuilder query,
  ) {
    return rows.where((row) {
      for (final filter in query.filters) {
        final actual = _fieldValue(row, filter.column);
        if (filter.isNullCheck) {
          if (actual != null) return false;
        } else if (actual?.toString() != filter.value?.toString()) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  int _compareValues(dynamic a, dynamic b) {
    if (a == null && b == null) return 0;
    if (a == null) return -1;
    if (b == null) return 1;
    final leftDate = DateTime.tryParse(a.toString());
    final rightDate = DateTime.tryParse(b.toString());
    if (leftDate != null && rightDate != null) return leftDate.compareTo(rightDate);
    if (a is num && b is num) return a.compareTo(b);
    return a.toString().compareTo(b.toString());
  }

  Map<String, dynamic> _mapOf(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.cast<String, dynamic>();
    throw const RunflareApiException('The API returned an invalid object.');
  }

  dynamic _single(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) throw const RunflareApiException('No rows returned.');
    if (rows.length > 1) throw const RunflareApiException('Multiple rows returned.');
    return rows.single;
  }

  Future<List<Map<String, dynamic>>> _snapshot(String table, RealtimeFilter? filter) async {
    switch (table) {
      case 'orders':
        var rows = await _loadOrders();
        if (filter != null) {
          rows = rows.where((r) => r[filter.column]?.toString() == filter.value.toString()).toList();
        }
        return rows;
      case 'profiles':
        final row = _mapOf(await _request('GET', '/profile'));
        return [row];
      case 'ticket_messages':
        if (filter?.column == 'ticket_id') {
          return _loadTicketMessages(filter!.value.toString());
        }
        final data = (await _request('GET', '/ticket-messages') as Map)
            .cast<String, dynamic>();
        return (data['messages'] as List? ?? const [])
            .map((item) => _ticketMessageAsSupabase(
                  (item as Map).cast<String, dynamic>(),
                ))
            .toList();
      default:
        return const [];
    }
  }

  Future<void> close() async {
    for (final channel in _channels.toList()) {
      await channel.unsubscribe();
    }
    _http.close();
    await auth.dispose();
  }
}

class RunflareAuth {
  RunflareAuth(this._client);

  final RunflareClient _client;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();

  Session? get currentSession => _client._session;
  RunflareUser? get currentUser => _client._session?.user;
  Stream<AuthState> get onAuthStateChange => _controller.stream;

  void emit(AuthChangeEvent event) {
    if (!_controller.isClosed) {
      _controller.add(AuthState(event, currentSession));
    }
  }

  Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  }) async {
    try {
      final data = await _client._request(
        'POST',
        '/auth/login',
        authenticated: false,
        body: {'email': email, 'password': password},
      );
      final session = Session.fromJson(_client._mapOf(data));
      await _client._setSession(session, AuthChangeEvent.signedIn);
      return AuthResponse(session: session, user: session.user);
    } on RunflareApiException catch (e) {
      throw AuthException(e.message, statusCode: e.statusCode, code: e.code);
    }
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    Map<String, dynamic>? data,
  }) async {
    try {
      final dataResponse = await _client._request(
        'POST',
        '/auth/register',
        authenticated: false,
        body: {
          'email': email,
          'password': password,
          'fullName': data?['full_name']?.toString() ?? '',
        },
      );
      final session = Session.fromJson(_client._mapOf(dataResponse));
      await _client._setSession(session, AuthChangeEvent.signedIn);
      return AuthResponse(session: session, user: session.user);
    } on RunflareApiException catch (e) {
      throw AuthException(e.message, statusCode: e.statusCode, code: e.code);
    }
  }

  Future<AuthResponse?> refreshSession({bool emitEvent = false}) async {
    final current = _client._session;
    if (current == null || current.refreshToken.isEmpty) {
      await _client._clearSession();
      return null;
    }
    try {
      final response = await _client._request(
        'POST',
        '/auth/refresh',
        authenticated: false,
        retryUnauthorized: false,
        body: {'refreshToken': current.refreshToken},
      );
      final session = Session.fromJson(_client._mapOf(response));
      await _client._setSession(
        session,
        emitEvent ? AuthChangeEvent.tokenRefreshed : AuthChangeEvent.initialSession,
      );
      return AuthResponse(session: session, user: session.user);
    } on RunflareApiException {
      await _client._clearSession();
      if (emitEvent) emit(AuthChangeEvent.signedOut);
      return null;
    }
  }

  Future<void> signOut() async {
    final current = _client._session;
    if (current != null) {
      try {
        await _client._request(
          'POST',
          '/auth/logout',
          authenticated: false,
          body: {'refreshToken': current.refreshToken},
        );
      } catch (_) {
        // Local sign-out must still succeed when the service is unreachable.
      }
    }
    await _client._setSession(null, AuthChangeEvent.signedOut);
  }

  Future<AuthResponse> updateUser(UserAttributes attributes) async {
    final name = attributes.data?['full_name']?.toString();
    if (name == null || name.trim().isEmpty) {
      throw const AuthException('invalid_full_name');
    }
    try {
      final result = await _client._request(
        'PATCH',
        '/profile',
        body: {'full_name': name.trim()},
      );
      final profile = _client._mapOf(result);
      final current = _client._session;
      if (current == null) throw const AuthException('unauthorized');
      final updatedUser = current.user.copyWith(
        fullName: profile['full_name']?.toString() ?? name.trim(),
      );
      final updated = current.copyWith(user: updatedUser);
      await _client._setSession(updated, AuthChangeEvent.userUpdated);
      return AuthResponse(session: updated, user: updatedUser);
    } on RunflareApiException catch (e) {
      throw AuthException(e.message, statusCode: e.statusCode, code: e.code);
    }
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}

class RunflareQueryBuilder implements Future<dynamic> {
  RunflareQueryBuilder(this._client, this.table);

  final RunflareClient _client;
  final String table;
  _QueryAction action = _QueryAction.select;
  String? columns;
  final Map<String, dynamic> values = {};
  final List<_QueryFilter> filters = [];
  final List<_QueryOrder> orders = [];
  bool singleRow = false;
  bool selectAfterWrite = false;

  RunflareQueryBuilder select([String? columns]) {
    this.columns = columns;
    if (action != _QueryAction.select) selectAfterWrite = true;
    return this;
  }

  RunflareQueryBuilder eq(String column, dynamic value) {
    filters.add(_QueryFilter(column, value, false));
    return this;
  }

  RunflareQueryBuilder isFilter(String column, dynamic value) {
    filters.add(_QueryFilter(column, value, value == null));
    return this;
  }

  RunflareQueryBuilder order(String column, {bool ascending = true}) {
    orders.add(_QueryOrder(column, ascending));
    return this;
  }

  RunflareQueryBuilder single() {
    singleRow = true;
    return this;
  }

  RunflareQueryBuilder insert(Map<String, dynamic> values) {
    action = _QueryAction.insert;
    this.values
      ..clear()
      ..addAll(values);
    return this;
  }

  RunflareQueryBuilder update(Map<String, dynamic> values) {
    action = _QueryAction.update;
    this.values
      ..clear()
      ..addAll(values);
    return this;
  }

  RunflareQueryBuilder delete() {
    action = _QueryAction.delete;
    return this;
  }

  dynamic filterValue(String column) {
    for (final filter in filters) {
      if (filter.column == column) return filter.value;
    }
    return null;
  }

  Future<dynamic> asFuture() => _client._executeQuery(this);

  @override
  Stream<dynamic> asStream() => asFuture().asStream();

  @override
  Future<dynamic> catchError(
    Function onError, {
    bool Function(Object error)? test,
  }) =>
      asFuture().catchError(onError, test: test);

  @override
  Future<R> then<R>(
    FutureOr<R> Function(dynamic value) onValue, {
    Function? onError,
  }) =>
      asFuture().then<R>(onValue, onError: onError);

  @override
  Future<dynamic> timeout(
    Duration timeLimit, {
    FutureOr<dynamic> Function()? onTimeout,
  }) =>
      asFuture().timeout(timeLimit, onTimeout: onTimeout);

  @override
  Future<dynamic> whenComplete(FutureOr<void> Function() action) =>
      asFuture().whenComplete(action);
}

enum _QueryAction { select, insert, update, delete }

extension on _QueryAction {
  String get name => switch (this) {
        _QueryAction.select => 'select',
        _QueryAction.insert => 'insert',
        _QueryAction.update => 'update',
        _QueryAction.delete => 'delete',
      };
}

class _QueryFilter {
  const _QueryFilter(this.column, this.value, this.isNullCheck);
  final String column;
  final dynamic value;
  final bool isNullCheck;
}

class _QueryOrder {
  const _QueryOrder(this.column, this.ascending);
  final String column;
  final bool ascending;
}

class RunflareRealtimeChannel {
  RunflareRealtimeChannel(this._client, this.name);

  final RunflareClient _client;
  final String name;
  final List<_RealtimeSubscription> _subscriptions = [];
  Timer? _timer;
  bool _polling = false;
  bool _started = false;

  RunflareRealtimeChannel onTableChanges({
    required RealtimeEvent event,
    required String schema,
    required String table,
    RealtimeFilter? filter,
    required RealtimeCallback callback,
  }) {
    _subscriptions.add(
      _RealtimeSubscription(
        event: event,
        table: table,
        filter: filter,
        callback: callback,
      ),
    );
    return this;
  }

  RunflareRealtimeChannel subscribe() {
    if (_started) return this;
    _started = true;
    unawaited(_poll(initial: true));
    _timer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(_poll()),
    );
    return this;
  }

  Future<void> _poll({bool initial = false}) async {
    // All compatibility realtime subscriptions represent authenticated user
    // data. Do not keep issuing protected REST requests after sign-out.
    if (_polling ||
        _subscriptions.isEmpty ||
        _client.auth.currentSession == null) {
      return;
    }
    _polling = true;
    try {
      for (final subscription in _subscriptions) {
        if (_client.auth.currentSession == null) break;
        final rows = await _client._snapshot(
          subscription.table,
          subscription.filter,
        );
        final current = <String, Map<String, dynamic>>{
          for (final row in rows)
            if (row['id'] != null) row['id'].toString(): row,
        };
        if (!subscription.hasSnapshot || initial) {
          subscription.snapshot = current;
          subscription.hasSnapshot = true;
          continue;
        }
        for (final entry in current.entries) {
          final previous = subscription.snapshot[entry.key];
          if (previous == null) {
            if (subscription.event == RealtimeEvent.all ||
                subscription.event == RealtimeEvent.insert) {
              subscription.callback(
                RealtimePayload(
                  newRecord: entry.value,
                  oldRecord: const {},
                ),
              );
            }
          } else if (!_sameRecord(previous, entry.value)) {
            if (subscription.event == RealtimeEvent.all ||
                subscription.event == RealtimeEvent.update) {
              subscription.callback(
                RealtimePayload(
                  newRecord: entry.value,
                  oldRecord: previous,
                ),
              );
            }
          }
        }
        for (final entry in subscription.snapshot.entries) {
          if (!current.containsKey(entry.key) &&
              (subscription.event == RealtimeEvent.all ||
                  subscription.event == RealtimeEvent.delete)) {
            subscription.callback(
              RealtimePayload(
                newRecord: const {},
                oldRecord: entry.value,
              ),
            );
          }
        }
        subscription.snapshot = current;
      }
    } catch (_) {
      // The next polling cycle retries. Manual refresh remains available.
    } finally {
      _polling = false;
    }
  }

  bool _sameRecord(Map<String, dynamic> a, Map<String, dynamic> b) =>
      jsonEncode(a) == jsonEncode(b);

  Future<void> unsubscribe() async {
    _timer?.cancel();
    _timer = null;
    _subscriptions.clear();
    _started = false;
  }
}

class _RealtimeSubscription {
  _RealtimeSubscription({
    required this.event,
    required this.table,
    required this.filter,
    required this.callback,
  });

  final RealtimeEvent event;
  final String table;
  final RealtimeFilter? filter;
  final RealtimeCallback callback;
  Map<String, Map<String, dynamic>> snapshot = {};
  bool hasSnapshot = false;
}

typedef RealtimeChannel = RunflareRealtimeChannel;

/// Backwards-compatible name used by the existing data layer. Every operation
/// is sent to the Runflare HTTP API; this is not a Supabase client.
final RunflareClient runflare = RunflareClient.instance;
