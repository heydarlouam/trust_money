import 'package:supabase_flutter/supabase_flutter.dart';

/// Single shared Supabase client for the whole app.
/// Extracted from main.dart so profile modules can use it without importing
/// main.dart (which would create an import cycle).
final supabase = Supabase.instance.client;
