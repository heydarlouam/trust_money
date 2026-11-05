import 'package:flutter/material.dart';
import '../../backend/services/auth_service.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _auth = AuthService();
  bool _loading = false, _showPass = true;
  String? _error;
  String? _successMessage;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _loading = true; _error = null; _successMessage = null; });
    final r = await _auth.signUp(
      email: _emailCtrl.text.trim(),
      password: _passCtrl.text,
      fullName: _nameCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (r.success) {
      setState(() => _successMessage = r.message);
    } else {
      setState(() => _error = r.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: const Color(0xFFD32F2F),
        foregroundColor: Colors.white,
        title: const Text('ثبت نام'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 80, height: 80,
                      decoration: BoxDecoration(color: const Color(0xFFD32F2F), borderRadius: BorderRadius.circular(20)),
                      child: const Icon(Icons.account_balance_wallet, size: 40, color: Colors.white),
                    ),
                    const SizedBox(height: 24),
                    const Text('ایجاد حساب کاربری', textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Color(0xFFD32F2F))),
                    const SizedBox(height: 8),
                    Text('برای ثبت نام اطلاعات زیر را وارد کنید', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: Colors.grey[600])),
                    const SizedBox(height: 32),
                    if (_successMessage != null)
                      Container(
                        padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(color: Colors.green[50], borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.green[200]!)),
                        child: Row(children: [
                          Icon(Icons.check_circle_outline, color: Colors.green[700], size: 20),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_successMessage!, style: TextStyle(color: Colors.green[700]))),
                        ]),
                      ),
                    if (_error != null)
                      Container(
                        padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(color: Colors.red[50], borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.red[200]!)),
                        child: Row(children: [
                          Icon(Icons.error_outline, color: Colors.red[700], size: 20),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_error!, style: TextStyle(color: Colors.red[700]))),
                        ]),
                      ),
                    TextFormField(
                      controller: _nameCtrl, textDirection: TextDirection.rtl,
                      decoration: InputDecoration(
                        labelText: 'نام کامل', prefixIcon: const Icon(Icons.person_outline, color: Color(0xFFD32F2F)),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFD32F2F), width: 2)),
                        filled: true, fillColor: Colors.grey[50],
                      ),
                      validator: (v) => v == null || v.trim().isEmpty ? 'نام را وارد کنید' : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _emailCtrl, keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr, textAlign: TextAlign.left,
                      decoration: InputDecoration(
                        labelText: 'ایمیل', prefixIcon: const Icon(Icons.email_outlined, color: Color(0xFFD32F2F)),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFD32F2F), width: 2)),
                        filled: true, fillColor: Colors.grey[50],
                      ),
                      validator: (v) => v == null || !v.contains('@') ? 'ایمیل معتبر وارد کنید' : null,
                    ),
                    TextFormField(
                      controller: _passCtrl, obscureText: _showPass, textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: 'رمز عبور', prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFFD32F2F)),
                        suffixIcon: IconButton(icon: Icon(_showPass ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _showPass = !_showPass)),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFD32F2F), width: 2)),
                        filled: true, fillColor: Colors.grey[50],
                      ),
                      validator: (v) => v == null || v.length < 6 ? 'رمز عبور حداقل ۶ کاراکتر' : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _confirmCtrl, obscureText: _showPass, textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: 'تکرار رمز عبور', prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFFD32F2F)),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFD32F2F), width: 2)),
                        filled: true, fillColor: Colors.grey[50],
                      ),
                      validator: (v) => v != _passCtrl.text ? 'رمزها یکسان نیستند' : null,
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _register,
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                        child: _loading
                            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, valueColor: AlwaysStoppedAnimation(Colors.white)))
                            : const Text('ثبت نام', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text('قبلاً ثبت نام کرده‌اید؟', style: TextStyle(color: Colors.grey[600])),
                      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('ورود', style: TextStyle(color: Color(0xFFD32F2F), fontWeight: FontWeight.bold))),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
