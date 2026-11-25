import 'package:flutter/material.dart';
import 'package:trust_money/core/helpers.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/features/profile/profile_models.dart';
import 'package:trust_money/features/profile/profile_widgets.dart';
import 'package:trust_money/core/text_formatters.dart';

class WithdrawScreen extends StatefulWidget {
  const WithdrawScreen({super.key});

  @override
  State<WithdrawScreen> createState() => _WithdrawScreenState();
}

class _WithdrawScreenState extends State<WithdrawScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();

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
    _addressCtrl.dispose();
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

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final w = _selected;
    if (w == null) {
      showTopToast(context, 'Please select a wallet first');
      return;
    }
    final amount = double.parse(_amountCtrl.text.trim());
    final destination = _addressCtrl.text.trim();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Withdrawal'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SummaryRow(label: 'Type', value: 'Withdraw'),
            SummaryRow(label: 'Currency', value: w.name),
            SummaryRow(label: 'Network', value: w.network),
            SummaryRow(
              label: 'Amount',
              value: '${fmtAmount(amount)} ${w.currency}',
            ),
            const SizedBox(height: 8),
            const SummaryRow(label: 'Destination address', value: ''),
            Padding(
              padding: const EdgeInsets.only(left: 110),
              child: Text(
                destination,
                style: const TextStyle(fontSize: 12.5, height: 1.3),
              ),
            ),
            const SizedBox(height: 12),
            const InfoBanner(
              icon: Icons.warning_amber_rounded,
              message:
                  'Please double-check the destination address. Withdrawals '
                  'cannot be reversed once processed.',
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
        type: 'withdraw',
        amount: amount,
        currency: w.currency,
        network: w.network,
        destinationAddress: destination,
      );
      if (mounted) {
        showTopToast(
          context,
          'Withdrawal request submitted successfully',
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
            fallback: 'Failed to submit withdrawal request',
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
      appBar: AppBar(title: const Text('Withdraw')),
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
            'Withdrawal wallets are not configured yet. Please contact support.',
      );
    }
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_selected != null) ...[
            InfoBanner(
              icon: Icons.info_outline,
              message:
                  'Withdrawal requests are reviewed by our team before '
                  'processing. Status will appear in Transaction History.',
            ),
            const SizedBox(height: 16),
          ],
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
                _addressCtrl.clear();
              }),
            ),
          if (_selected != null) ...[
            const SizedBox(height: 16),
            const Text(
              'Step 2 — Withdrawal Details',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: const [NumericTextFormatter(allowDecimal: true)],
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
            const SizedBox(height: 12),
            TextFormField(
              controller: _addressCtrl,
              decoration: const InputDecoration(
                labelText: 'Destination address',
                hintText: 'Paste the wallet address to receive funds',
                prefixIcon: Icon(Icons.arrow_outward),
              ),
              maxLines: 2,
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return 'Destination address is required';
                if (t.length < 10) return 'Enter a valid wallet address';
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
                _submitting ? 'Submitting…' : 'Submit Withdrawal Request',
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
