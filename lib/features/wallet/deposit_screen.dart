import 'package:flutter/material.dart';
import 'package:trust_money/core/helpers.dart';
import 'package:flutter/services.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/features/profile/profile_models.dart';
import 'package:trust_money/features/profile/profile_widgets.dart';
import 'package:trust_money/core/text_formatters.dart';
import 'package:trust_money/core/theme.dart';

class DepositScreen extends StatefulWidget {
  const DepositScreen({super.key});

  @override
  State<DepositScreen> createState() => _DepositScreenState();
}

class _DepositScreenState extends State<DepositScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();

  List<WalletModel> _wallets = [];
  WalletModel? _selected;
  bool _loading = true;
  String? _error;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadWallets();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadWallets() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final wallets = await fetchActiveWallets();
      if (!mounted) return;
      setState(() {
        _wallets = wallets;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlySupabaseError(e, fallback: 'Failed to load wallets');
        _loading = false;
      });
    }
  }

  Future<void> _copyAddress() async {
    final w = _selected;
    if (w == null || w.walletAddress.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: w.walletAddress));
    if (mounted) showTopToast(context, 'Address copied', ok: true);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final w = _selected;
    if (w == null) {
      showTopToast(context, 'Please select a wallet first');
      return;
    }
    final amount = double.parse(_amountCtrl.text.trim());

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Deposit'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SummaryRow(label: 'Type', value: 'Deposit'),
            SummaryRow(label: 'Currency', value: w.name),
            SummaryRow(label: 'Network', value: w.network),
            SummaryRow(
              label: 'Amount',
              value: '${fmtAmount(amount)} ${w.currency}',
            ),
            const SizedBox(height: 8),
            const SummaryRow(label: 'Receive address', value: ''),
            Padding(
              padding: const EdgeInsets.only(left: 110),
              child: Text(
                w.walletAddress,
                style: const TextStyle(fontSize: 12.5, height: 1.3),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _submitting = true);
    try {
      await insertTransaction(
        type: 'deposit',
        amount: amount,
        currency: w.currency,
        network: w.network,
      );
      if (mounted) {
        showTopToast(
          context,
          'Deposit request submitted successfully',
          ok: true,
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        showTopToast(
          context,
          friendlySupabaseError(
            e,
            fallback: 'Failed to submit deposit request',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Deposit')),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ErrorState(message: _error!, onRetry: _loadWallets);
    }
    if (_wallets.isEmpty) {
      return const EmptyState(
        icon: Icons.account_balance_wallet_outlined,
        title: 'No wallets available',
        subtitle:
            'Deposit wallets are not configured yet. Please contact support.',
      );
    }
    return Form(
      key: _formKey,
      child: RefreshIndicator(
        onRefresh: _loadWallets,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Step 1 — Select Wallet',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            for (final w in _wallets)
              WalletSelectorCard(
                wallet: w,
                selected: w.id == _selected?.id,
                onTap: () => setState(() {
                  _selected = w;
                  _amountCtrl.clear();
                }),
              ),
            if (_selected != null) ...[
              const SizedBox(height: 16),
              const Text(
                'Step 2 — Deposit Address',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              _AddressCard(wallet: _selected!, onCopy: _copyAddress),
              const SizedBox(height: 16),
              InfoBanner(
                icon: Icons.warning_amber_rounded,
                message:
                    'Only send ${_selected!.currency} on the ${_selected!.network} '
                    'network to this address. Sending other assets or using another '
                    'network may result in permanent loss.',
              ),
              const SizedBox(height: 16),
              const Text(
                'Step 3 — Amount',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: const [
                  NumericTextFormatter(allowDecimal: true),
                ],
                decoration: InputDecoration(
                  labelText: 'Amount',
                  suffixText: _selected!.currency,
                  prefixIcon: const Icon(Icons.payments_outlined),
                ),
                validator: (v) {
                  final t = v?.trim() ?? '';
                  if (t.isEmpty) return 'Amount is required';
                  final n = double.tryParse(t.replaceAll(',', ''));
                  if (n == null || !n.isFinite || n <= 0) {
                    return 'Enter an amount greater than zero';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _submitting ? null : _submit,
                icon: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline),
                label: Text(
                  _submitting ? 'Submitting…' : 'Submit Deposit Request',
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.wallet, required this.onCopy});

  final WalletModel wallet;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kCardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2A2E39)),
      ),
      child: Row(
        children: [
          WalletNetworkImage(wallet: wallet, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: SelectableText(
              wallet.walletAddress,
              style: const TextStyle(
                fontSize: 13,
                fontFamily: 'monospace',
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: onCopy,
            tooltip: 'Copy address',
            icon: const Icon(Icons.copy_rounded),
            color: Colors.red.shade700,
          ),
        ],
      ),
    );
  }
}
