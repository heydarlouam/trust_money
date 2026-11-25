import 'package:flutter/material.dart';

/// پیام از بالای صفحه که به پایین لغزش می‌کند.
///
/// - [ok] == true  → سبز (موفقیت)
/// - [info] == true → کهربایی (هشدار)
/// - هر دو false      → قرمز (خطا)
void showTopToast(
  BuildContext context,
  String message, {
  bool ok = false,
  bool info = false,
}) {
  final overlay = Overlay.of(context);
  final color = ok
      ? const Color(0xFF26A69A)
      : info
      ? const Color(0xFFFFB74D)
      : const Color(0xFFEF5350);

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _TopToast(
      message: message,
      color: color,
      icon: ok
          ? Icons.check_circle_outline
          : info
          ? Icons.warning_amber_rounded
          : Icons.error_outline,
    ),
  );
  overlay.insert(entry);
  Future.delayed(const Duration(milliseconds: 3000), () {
    if (entry.mounted) entry.remove();
  });
}

class _TopToast extends StatefulWidget {
  const _TopToast({
    required this.message,
    required this.color,
    required this.icon,
  });

  final String message;
  final Color color;
  final IconData icon;

  @override
  State<_TopToast> createState() => _TopToastState();
}

class _TopToastState extends State<_TopToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _slide;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _slide = Tween<double>(
      begin: -1.2,
      end: 0,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack));
    _fade = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeIn));
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        return Positioned(
          top: top + 8,
          left: 16,
          right: 16,
          child: IgnorePointer(
            child: Transform.translate(
              offset: Offset(0, _slide.value * 90),
              child: Opacity(
                opacity: _fade.value,
                child: Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(14),
                  color: widget.color,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(widget.icon, color: Colors.white, size: 22),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            widget.message,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
