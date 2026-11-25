// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

// `package:shared_preferences` وابستگی transitive است؛ این تست فقط برای
// mock کردن storage محلی Supabase از آن استفاده می‌کند.
// ignore_for_file: depend_on_referenced_packages

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trust_money/main.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      publishableKey: 'test-key',
      authOptions: FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  testWidgets('App builds and shows bottom navigation', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Trading'), findsOneWidget);

    // Advance fake time so one-shot timers (timeouts, one-off delays) fire.
    await tester.pump(const Duration(seconds: 120));

    // Unmount so screen dispose() cancels periodic timers before the test ends.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(find.byType(NavigationBar), findsNothing);
  });
}
