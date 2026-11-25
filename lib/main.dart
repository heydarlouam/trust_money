import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trust_money/core/theme.dart';
import 'package:trust_money/features/home/home_screen.dart';
import 'package:trust_money/features/profile/unread_controller.dart';

// ============================================================
// ۱. مقداردهی اولیه Supabase
// ============================================================
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: 'https://qbnwvshmbulwznxifmpe.supabase.co',
    publishableKey: 'sb_publishable_77kaIpI7ern3_Nir1u8k1g_M7T6kmUo',
  );
  runApp(const MyApp());
}

// ============================================================
// اپ اصلی
// ============================================================
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // UnreadController is an app-wide ChangeNotifier (already owns the global
    // Realtime subscription for ticket messages). Expose it through Provider
    // so feature screens can consume it with context.watch/Consumer.
    return ChangeNotifierProvider.value(
      value: UnreadController.instance,
      child: MaterialApp(
        title: 'Trust Money',
        debugShowCheckedModeBanner: false,
        themeMode: ThemeMode.dark,
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.red,
            brightness: Brightness.dark,
            primary: Colors.red.shade700,
            onPrimary: Colors.white,
            surface: kCardColor,
            onSurface: kTextColor,
            surfaceContainerLowest: kBgColor,
            surfaceContainerLow: kCardColor,
            surfaceContainer: kCardColor,
            surfaceContainerHigh: kCardColor,
            surfaceContainerHighest: kBorderColor,
          ),
          useMaterial3: true,
          scaffoldBackgroundColor: kBgColor,
          canvasColor: kBgColor,
          appBarTheme: const AppBarTheme(
            backgroundColor: kBgColor,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Color(0x33FFFFFF)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          chipTheme: ChipThemeData(
            backgroundColor: kCardColor,
            selectedColor: Colors.red.shade700,
            side: const BorderSide(color: kBorderColor),
            labelStyle: const TextStyle(color: kTextColor),
            secondaryLabelStyle: const TextStyle(color: Colors.white),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          navigationBarTheme: NavigationBarThemeData(
            backgroundColor: kCardColor,
            indicatorColor: Colors.red.withValues(alpha: 0.14),
            iconTheme: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return IconThemeData(
                color: selected ? Colors.red.shade400 : kGreyText,
              );
            }),
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return TextStyle(
                color: selected ? Colors.red.shade400 : kGreyText,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              );
            }),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: kCardColor,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: kBorderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: kBorderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Colors.red, width: 2),
            ),
            prefixIconColor: Colors.red.shade700,
          ),
        ),
        home: const HomeScreen(),
      ),
    );
  }
}
