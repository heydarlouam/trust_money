import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trust_money/core/supabase_client.dart';

/// Feature-level state for the signed-in user's own profile row.
///
/// Owns the profile data (`full_name`, `balance`, `role`, ...), the loading
/// flag, and the name-editing flow (including success/error messages).
///
/// Intentionally kept focused: admin user management, ticket handling, and
/// the auth session remain outside this provider.
class ProfileProvider extends ChangeNotifier {
  Map<String, dynamic>? _profile;
  bool _loading = false;
  bool _saving = false;
  bool _editing = false;
  String? _error;
  String? _successMessage;
  int _successMessageId = 0;

  Map<String, dynamic>? get profile => _profile;
  bool get loading => _loading;
  bool get saving => _saving;
  bool get editing => _editing;
  String? get error => _error;
  String? get successMessage => _successMessage;
  String? get role => _profile?['role'] as String?;
  bool get isAdmin => role == 'admin';

  /// Fetches the current user's profile row.
  ///
  /// [silent] is used by periodic background refreshes: it updates the data
  /// without toggling the skeleton/error UI.
  Future<void> loadProfile({bool silent = false}) async {
    if (!silent) {
      _loading = true;
      _error = null;
      notifyListeners();
    }
    try {
      final user = supabase.auth.currentUser;
      if (user == null) return;
      final data = await supabase
          .from('profiles')
          .select('id, full_name, balance, role, created_at')
          .eq('id', user.id)
          .single();
      _profile = data;
      _loading = false;
      notifyListeners();
    } catch (_) {
      if (!silent) {
        _error = 'Failed to load profile.';
        _loading = false;
        notifyListeners();
      }
    }
  }

  void beginEdit() {
    _editing = true;
    _error = null;
    _successMessage = null;
    notifyListeners();
  }

  void cancelEdit() {
    _editing = false;
    _error = null;
    _successMessage = null;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// Persists the new display name via the existing Supabase calls.
  Future<void> saveName(String newName) async {
    if (newName.isEmpty) {
      _error = 'Name cannot be empty.';
      notifyListeners();
      return;
    }
    _saving = true;
    _error = null;
    _successMessage = null;
    notifyListeners();
    try {
      final user = supabase.auth.currentUser!;
      await supabase
          .from('profiles')
          .update({'full_name': newName})
          .eq('id', user.id);
      await supabase.auth.updateUser(
        UserAttributes(data: {'full_name': newName}),
      );
      _profile!['full_name'] = newName;
      _editing = false;
      final id = ++_successMessageId;
      _successMessage = 'Profile updated successfully.';
      notifyListeners();
      Future.delayed(const Duration(seconds: 3), () {
        if (id == _successMessageId) {
          _successMessage = null;
          notifyListeners();
        }
      });
    } catch (_) {
      _error = 'Failed to update profile.';
    } finally {
      _saving = false;
      notifyListeners();
    }
  }
}
