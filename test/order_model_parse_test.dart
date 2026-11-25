import 'package:flutter_test/flutter_test.dart';
import 'package:trust_money/features/trading/order_model.dart';

void main() {
  test('OrderModel.fromJson tolerates null numerics (pending orders)', () {
    final json = {
      'id': 'o1',
      'user_id': 'u1',
      'symbol': 'XAUUSD',
      'side': 'buy',
      'order_type': 'limit',
      'size': null,
      'entry_price': null,
      'pending_price': 2500.5,
      'closed_price': null,
      'exit_price': null,
      'take_profit': null,
      'stop_loss': null,
      'status': 'pending',
      'pnl': null,
      'commission': null,
      'leverage': null,
      'margin': null,
      'created_at': '2026-11-14T10:00:00Z',
      'closed_at': null,
    };

    final o = OrderModel.fromJson(json);

    expect(o.size, 0.0);
    expect(o.entryPrice, isNull);
    expect(o.pendingPrice, 2500.5);
    expect(o.exitPrice, isNull);
    expect(o.commission, 0.0);
    expect(o.leverage, 1);
    expect(o.margin, 0.0);
    expect(o.status, 'pending');
    expect(o.closedAt, isNull);
    expect(o.createdAt, isNotNull);
  });

  test('OrderModel.fromJson parses a normal market order', () {
    final json = {
      'id': 'o2',
      'user_id': 'u1',
      'symbol': 'EURUSD',
      'side': 'sell',
      'order_type': 'market',
      'size': 0.5,
      'entry_price': 1.0850,
      'pending_price': null,
      'closed_price': 1.0800,
      'take_profit': null,
      'stop_loss': null,
      'status': 'closed',
      'pnl': 25.0,
      'commission': 1.2,
      'leverage': 100,
      'margin': 542.5,
      'created_at': '2026-11-13T09:00:00Z',
      'closed_at': '2026-11-13T12:30:00Z',
    };

    final o = OrderModel.fromJson(json);

    expect(o.size, 0.5);
    expect(o.entryPrice, 1.0850);
    expect(o.pendingPrice, isNull);
    expect(o.exitPrice, 1.0800);
    expect(o.pnl, 25.0);
    expect(o.commission, 1.2);
    expect(o.leverage, 100);
    expect(o.margin, 542.5);
    expect(o.closedAt, isNotNull);
  });

  test('OrderModel.fromJson uses exit_price when closed_price is absent', () {
    final json = {
      'id': 'o3',
      'user_id': 'u1',
      'symbol': 'BTCUSD',
      'side': 'buy',
      'order_type': 'market',
      'size': 0.01,
      'entry_price': 67000,
      'pending_price': null,
      'closed_price': null,
      'exit_price': 68000,
      'take_profit': null,
      'stop_loss': null,
      'status': 'closed',
      'pnl': 10.0,
      'commission': 0.4,
      'leverage': 300,
      'margin': 2.23,
      'created_at': '2026-11-12T08:00:00Z',
      'closed_at': '2026-11-12T09:00:00Z',
    };

    final o = OrderModel.fromJson(json);

    expect(o.exitPrice, 68000);
  });

  test('OrderModel.fromJson prefers closed_price over exit_price', () {
    final json = {
      'id': 'o4',
      'user_id': 'u1',
      'symbol': 'ETHUSD',
      'side': 'buy',
      'order_type': 'market',
      'size': 0.1,
      'entry_price': 3000,
      'pending_price': null,
      'closed_price': 3100,
      'exit_price': 3050,
      'take_profit': null,
      'stop_loss': null,
      'status': 'closed',
      'pnl': 10.0,
      'commission': 0.4,
      'leverage': 300,
      'margin': 1.0,
      'created_at': '2026-11-11T08:00:00Z',
      'closed_at': '2026-11-11T09:00:00Z',
    };

    final o = OrderModel.fromJson(json);

    expect(o.exitPrice, 3100);
  });

  test('OrderModel.fromJson does not crash on null created_at', () {
    final json = {
      'id': 'o5',
      'user_id': 'u1',
      'symbol': 'UKOIL',
      'side': 'sell',
      'order_type': 'market',
      'size': 1,
      'entry_price': null,
      'pending_price': null,
      'closed_price': null,
      'take_profit': null,
      'stop_loss': null,
      'status': 'open',
      'pnl': null,
      'commission': 0,
      'leverage': 300,
      'margin': 0,
      'created_at': null,
      'closed_at': null,
    };

    final o = OrderModel.fromJson(json);

    expect(o.createdAt, isNull);
    expect(o.closedAt, isNull);
    expect(o.entryPrice, isNull);
  });
}
