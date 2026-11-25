import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:trust_money/features/profile/profile_models.dart';
import 'package:trust_money/core/helpers.dart';
import 'package:trust_money/core/theme.dart';
import 'package:trust_money/core/web/wallet_img_view_stub.dart'
    if (dart.library.html) 'package:trust_money/core/web/wallet_img_view.dart';

// ============================================================
// Badges
// ============================================================

Color txStatusColor(String status) => switch (status.toLowerCase()) {
  'pending' => const Color(0xFFFFB74D),
  'processing' => const Color(0xFF4FC3F7),
  'completed' => const Color(0xFF26A69A),
  'rejected' => const Color(0xFFEF5350),
  _ => kGreyText,
};

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final color = txStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        capitalize(status),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class TicketStatusBadge extends StatelessWidget {
  const TicketStatusBadge(this.status, {super.key});
  final String status;

  Color get _color => switch (status.toLowerCase()) {
    'open' => const Color(0xFF4FC3F7),
    'in_progress' => const Color(0xFFFFB74D),
    'closed' => kGreyText,
    _ => kGreyText,
  };

  @override
  Widget build(BuildContext context) {
    final color = _color;
    final label = switch (status.toLowerCase()) {
      'in_progress' => 'In Progress',
      _ => capitalize(status),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class PriorityBadge extends StatelessWidget {
  const PriorityBadge(this.priority, {super.key});
  final String priority;

  Color get _color => switch (priority.toLowerCase()) {
    'low' => kGreyText,
    'normal' => const Color(0xFF4FC3F7),
    'high' => const Color(0xFFFFB74D),
    'urgent' => const Color(0xFFEF5350),
    _ => kGreyText,
  };

  @override
  Widget build(BuildContext context) {
    final color = _color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        capitalize(priority),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

// ============================================================
// States
// ============================================================

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: kGreyText),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kGreyText, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 56, color: Color(0xFFEF5350)),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: kGreyText, fontSize: 14),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// Profile module entry card
// ============================================================

class ProfileModuleCard extends StatelessWidget {
  const ProfileModuleCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingBadge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// When non-null, replaces the chevron with a compact unread badge.
  final String? trailingBadge;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.red.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: Colors.red.shade700),
        ),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: kGreyText, fontSize: 12.5),
        ),
        trailing: trailingBadge != null
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.red.shade700,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  trailingBadge!,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            : const Icon(Icons.chevron_right, color: kGreyText),
      ),
    );
  }
}

// ============================================================
// Wallet selection card (used by Deposit & Withdraw)
// ============================================================

class WalletSelectorCard extends StatelessWidget {
  const WalletSelectorCard({
    super.key,
    required this.wallet,
    required this.selected,
    required this.onTap,
  });

  final WalletModel wallet;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? Colors.red.shade700
        : const Color(0xFF2A2E39);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? Colors.red.withValues(alpha: 0.08) : kCardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: selected ? 1.6 : 1),
          ),
          child: Row(
            children: [
              WalletNetworkImage(wallet: wallet),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      wallet.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${wallet.currency} • ${wallet.network}',
                      style: const TextStyle(color: kGreyText, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected ? Icons.check_circle : Icons.radio_button_unchecked,
                color: selected ? Colors.red.shade700 : kGreyText,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletFallback extends StatelessWidget {
  const _WalletFallback(this.wallet);
  final WalletModel wallet;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: kBorderColor,
      alignment: Alignment.center,
      child: Text(
        wallet.currency.isNotEmpty ? wallet.currency.substring(0, 1) : '?',
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
    );
  }
}

/// Auto-advancing banner slider shown at the top of the profile page.
/// Cycles through promotional images every 3 seconds; the user can also
/// swipe manually.
class ProfileSlider extends StatefulWidget {
  const ProfileSlider({super.key});

  static const images = [
    'assets/images/516EAA81-7D2B-496A-82FD-E6999CF08FC4.PNG',
    'assets/images/77A143F8-97D9-4B99-A4A7-3954D83D1EE2.PNG',
    'assets/images/94CAC04B-32CA-41CA-A363-2C5C98073795.PNG',
    'assets/images/F872A570-58A8-46FE-B476-632AAF1C9138.PNG',
    'assets/images/IMG_1871.JPG',
  ];

  @override
  State<ProfileSlider> createState() => _ProfileSliderState();
}

class _ProfileSliderState extends State<ProfileSlider> {
  final _controller = PageController();
  Timer? _timer;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || !_controller.hasClients) return;
      final next = (_current + 1) % ProfileSlider.images.length;
      unawaited(
        _controller.animateToPage(
          next,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        ),
      );
      setState(() => _current = next);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kBorderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: AspectRatio(
            aspectRatio: 1260 / 540,
            child: PageView.builder(
              controller: _controller,
              itemCount: ProfileSlider.images.length,
              onPageChanged: (i) => setState(() => _current = i),
              itemBuilder: (context, i) => Image.asset(
                ProfileSlider.images[i],
                fit: BoxFit.fill,
                errorBuilder: (_, _, _) => Container(
                  color: kBorderColor,
                  alignment: Alignment.center,
                  child: const Icon(Icons.image_outlined, color: kGreyText),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < ProfileSlider.images.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _current ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == _current ? Colors.red.shade700 : kBorderColor,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Renders the wallet's network logo (image_url) inside a rounded box.
/// SVG URLs are rendered with flutter_svg; raster images with Image.network.
class WalletNetworkImage extends StatelessWidget {
  const WalletNetworkImage({super.key, required this.wallet, this.size = 40});

  final WalletModel wallet;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = wallet.imageUrl;
    final hasUrl = url != null && url.isNotEmpty;
    final fallbackText = wallet.currency.isNotEmpty
        ? wallet.currency.substring(0, 1)
        : '?';
    final fallback = _WalletFallback(wallet);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: size,
        height: size,
        child: !hasUrl
            ? fallback
            : url.toLowerCase().endsWith('.svg')
            ? SvgPicture.network(
                url,
                fit: BoxFit.cover,
                placeholderBuilder: (_) => fallback,
                errorBuilder: (_, _, _) => kIsWeb
                    ? webWalletImage(url, fallbackText: fallbackText)
                    : fallback,
              )
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => kIsWeb
                    ? webWalletImage(url, fallbackText: fallbackText)
                    : fallback,
              ),
      ),
    );
  }
}

// ============================================================
// Summary row (used in confirm dialogs)
// ============================================================

class SummaryRow extends StatelessWidget {
  const SummaryRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(color: kGreyText, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// Info banner (warnings / notices)
// ============================================================

class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.icon,
    required this.message,
    this.color = const Color(0xFFFFB74D),
  });

  final IconData icon;
  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
