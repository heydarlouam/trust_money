import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  /// آدرس URL سوپابیس - این رو باید از داشبورد سوپابیس بگیرید
  /// برو به: https://supabase.com/dashboard → پروژه → Settings → API
  static const String supabaseUrl = 'YOUR_SUPABASE_URL';

  /// کلید publishable (anon) - این رو هم از داشبورد سوپابیس بگیرید
  /// برو به: Settings → API → anon public
  static const String supabaseAnonKey = 'YOUR_SUPABASE_ANON_KEY';

  /// راه‌اندازی اولیه سوپابیس
  static Future<void> initialize() async {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabaseAnonKey,
      authOptions: const FlutterAuthClientOptions(
        // تنظیمات اضافی برای وب
        authFlowType: AuthFlowType.implicit,
      ),
    );
  }
}

