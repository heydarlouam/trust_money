import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  final SupabaseClient _client = Supabase.instance.client;

  /// ثبت نام کاربر جدید با ایمیل
  /// [email] ایمیل کاربر
  /// [password] رمز عبور
  /// [fullName] نام کامل کاربر
  /// [phone] شماره تلفن (اختیاری)
  Future<AuthResult> signUp({
    required String email,
    required String password,
    required String fullName,
    String? phone,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email,
        password: password,
        data: {
          'full_name': fullName,
          'phone': phone,
        },
      );

      if (response.user != null) {
        return AuthResult(
          success: true,
          message: 'ایمیل تأیید به inbox شما ارسال شد. لطفاً ایمیل را تأیید کنید.',
          user: AuthUser(
            id: response.user!.id,
            email: response.user!.email!,
            fullName: fullName,
            isEmailConfirmed: response.user!.emailConfirmedAt != null,
          ),
        );
      } else {
        return AuthResult(
          success: false,
          message: 'خطا در ثبت نام',
        );
      }
    } on AuthException catch (e) {
      return AuthResult(
        success: false,
        message: _parseAuthError(e.message),
      );
    } catch (e) {
      return AuthResult(
        success: false,
        message: 'خطای ناشناخته رخ داد',
      );
    }
  }

  /// ورود کاربر
  Future<AuthResult> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );

      if (response.user != null) {
        // بررسی تأیید ایمیل
        if (response.user!.emailConfirmedAt == null) {
          await signOut();
          return AuthResult(
            success: false,
            message: 'لطفاً ابتدا ایمیل خود را تأیید کنید. ایمیل تأیید مجدداً ارسال شد.',
          );
        }

        final userData = await _getUserProfile(response.user!.id);

        return AuthResult(
          success: true,
          message: 'ورود موفقیت‌آمیز',
          user: AuthUser(
            id: response.user!.id,
            email: response.user!.email!,
            fullName: userData?['full_name'] ?? '',
            phone: userData?['phone'],
            isEmailConfirmed: true,
          ),
        );
      } else {
        return AuthResult(
          success: false,
          message: 'ایمیل یا رمز عبور اشتباه است',
        );
      }
    } on AuthException catch (e) {
      return AuthResult(
        success: false,
        message: _parseAuthError(e.message),
      );
    } catch (e) {
      return AuthResult(
        success: false,
        message: 'خطای ناشناخته رخ داد',
      );
    }
  }

  /// خروج کاربر
  Future<void> signOut() async {
    await _client.auth.signOut();
  }

  /// دریافت اطلاعات کاربر فعلی
  AuthUser? getCurrentUser() {
    final user = _client.auth.currentUser;
    if (user == null) return null;

    return AuthUser(
      id: user.id,
      email: user.email!,
      fullName: user.userMetadata?['full_name'] ?? '',
      phone: user.userMetadata?['phone'],
      isEmailConfirmed: user.emailConfirmedAt != null,
    );
  }

  /// بررسی تأیید ایمیل
  bool isEmailConfirmed() {
    final user = _client.auth.currentUser;
    return user?.emailConfirmedAt != null;
  }

  /// ارسال مجدد ایمیل تأیید
  Future<void> resendConfirmationEmail(String email) async {
    await _client.auth.resend(
      type: OtpType.signup,
      email: email,
    );
  }

  /// دریافت پروفایل کاربر از دیتابیس
  Future<Map<String, dynamic>?> _getUserProfile(String userId) async {
    final response = await _client
        .from('profiles')
        .select()
        .eq('id', userId)
        .maybeSingle();
    return response;
  }

  /// تبدیل پیام خطا به فارسی
  String _parseAuthError(String message) {
    if (message.contains('already registered') ||
        message.contains('already exists')) {
      return 'این ایمیل قبلاً ثبت شده است';
    }
    if (message.contains('Invalid login credentials')) {
      return 'ایمیل یا رمز عبور اشتباه است';
    }
    if (message.contains('Email not confirmed')) {
      return 'ایمیل تأیید نشده است';
    }
    if (message.contains('weak password')) {
      return 'رمز عبور باید حداقل ۶ کاراکتر باشد';
    }
    return message;
  }

  /// Stream برای گوش دادن به تغییرات وضعیت auth
  Stream<AuthUser?> get authStateChanges {
    return _client.auth.onAuthStateChange.map((event) {
      if (event.session?.user != null) {
        return AuthUser(
          id: event.session!.user.id,
          email: event.session!.user.email!,
          fullName: event.session!.user.userMetadata?['full_name'] ?? '',
          phone: event.session!.user.userMetadata?['phone'],
          isEmailConfirmed: event.session!.user.emailConfirmedAt != null,
        );
      }
      return null;
    });
  }
}

/// نتیجه عملیات احراز هویت
class AuthResult {
  final bool success;
  final String message;
  final AuthUser? user;

  AuthResult({
    required this.success,
    required this.message,
    this.user,
  });
}

/// مدل کاربر
class AuthUser {
  final String id;
  final String email;
  final String fullName;
  final String? phone;
  final bool isEmailConfirmed;

  AuthUser({
    required this.id,
    required this.email,
    required this.fullName,
    this.phone,
    required this.isEmailConfirmed,
  });
}
