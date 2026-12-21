import 'package:flutter_test/flutter_test.dart';
import 'package:trust_money/core/helpers.dart';
import 'package:trust_money/core/runflare_client.dart';

void main() {
  group('friendlyApiError withdrawal validation', () {
    test('explains that open positions must be closed', () {
      final error = const RunflareApiException(
        'open_positions_must_be_closed',
        statusCode: 409,
      );

      expect(
        friendlyApiError(error),
        'You have open positions. Close all open positions before requesting a withdrawal.',
      );
    });

    test('explains that pending orders must be cancelled', () {
      final error = const RunflareApiException(
        'pending_orders_must_be_cancelled',
        statusCode: 409,
      );

      expect(
        friendlyApiError(error),
        'You have pending orders. Cancel all pending orders before requesting a withdrawal.',
      );
    });

    test('preserves unknown API details', () {
      final error = const RunflareApiException(
        'insufficient_balance',
        statusCode: 409,
      );

      expect(friendlyApiError(error), 'insufficient_balance');
    });
  });
}
