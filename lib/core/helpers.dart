// Shared, dependency-free helpers (formatting, parsing, error mapping).
//
// Library of pure functions used across `lib/features/**` so feature code stays
// focused on its own domain.
import 'package:trust_money/core/runflare_client.dart';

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

/// Converts Runflare API errors into understandable user-facing messages.
String friendlyApiError(
  Object e, {
  String fallback = 'Something went wrong',
}) {
  if (e is RunflareApiException && e.message.isNotEmpty) {
    switch (e.message) {
      case 'open_positions_must_be_closed':
        return 'You have open positions. Close all open positions before requesting a withdrawal.';
      case 'pending_orders_must_be_cancelled':
        return 'You have pending orders. Cancel all pending orders before requesting a withdrawal.';
      case 'invalid_or_expired_refresh_token':
      case 'unauthorized':
        return 'Your session has expired. Please sign in again.';
      default:
        return e.message;
    }
  }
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

/// Maps known trading API errors to user-friendly messages.
String orderErrorMessage(Object e, {String fallback = 'Error'}) {
  final s = e.toString();
  if (s.contains('Not authenticated')) return 'Please sign in to trade';
  if (s.contains('Account is liquidated')) {
    return 'Account is liquidated. Trading is disabled.';
  }
  if (s.contains('Insufficient margin')) {
    return 'Insufficient margin. Reduce your position size.';
  }
  if (s.contains('Insufficient commission')) {
    return 'Insufficient balance for commission.';
  }
  // The trading API raises 'Missing, invalid or stale quote for <symbol>'
  // (place_order / get_fresh_market_quote / settle_order). The legacy
  // 'No market price' text is kept for older deployments.
  if (s.contains('No market price') ||
      s.contains('Missing, invalid or stale quote')) {
    return 'Market price not available. Please try again.';
  }
  if (s.contains('Invalid pending price')) return 'Enter a valid price';
  if (s.contains('Instrument not found')) return 'Unknown symbol.';
  if (s.contains('Profile not found')) {
    return 'Profile not found. Please contact support.';
  }
  return '$fallback: $e';
}
