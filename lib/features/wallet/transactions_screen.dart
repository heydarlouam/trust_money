import 'package:flutter/material.dart';
import 'package:trust_money/core/helpers.dart';

import 'package:trust_money/features/profile/profile_models.dart';
import 'package:trust_money/features/profile/profile_widgets.dart';
import 'package:trust_money/core/theme.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  List<TransactionModel> _transactions = [];
  bool _loading = true;
  String? _error;

  String _typeFilter = 'all';
  String _statusFilter = 'all';

  static const _types = ['all', 'deposit', 'withdraw'];
  static const _statuses = [
    'all',
    'pending',
    'processing',
    'completed',
    'rejected',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final txs = await fetchTransactions();
      if (!mounted) return;
      setState(() {
        _transactions = txs;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlySupabaseError(
          e,
          fallback: 'Failed to load transactions',
        );
        _loading = false;
      });
    }
  }

  List<TransactionModel> get _filtered => _transactions.where((t) {
    final okType = _typeFilter == 'all' || t.type == _typeFilter;
    final okStatus = _statusFilter == 'all' || t.status == _statusFilter;
    return okType && okStatus;
  }).toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Transaction History')),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ErrorState(message: _error!, onRetry: _load);
    }
    final filtered = _filtered;
    if (filtered.isEmpty) {
      return Column(
        children: [
          _FilterBar(
            typeFilter: _typeFilter,
            statusFilter: _statusFilter,
            onTypeChanged: (v) => setState(() => _typeFilter = v),
            onStatusChanged: (v) => setState(() => _statusFilter = v),
          ),
          const Expanded(
            child: EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No transactions found',
              subtitle: 'Deposits and withdrawals you submit will appear here.',
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        _FilterBar(
          typeFilter: _typeFilter,
          statusFilter: _statusFilter,
          onTypeChanged: (v) => setState(() => _typeFilter = v),
          onStatusChanged: (v) => setState(() => _statusFilter = v),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final tx = filtered[i];
                return _TransactionCard(
                  tx: tx,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TransactionDetailScreen(tx: tx),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.typeFilter,
    required this.statusFilter,
    required this.onTypeChanged,
    required this.onStatusChanged,
  });

  final String typeFilter;
  final String statusFilter;
  final ValueChanged<String> onTypeChanged;
  final ValueChanged<String> onStatusChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 0, 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFF1B1E27))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Text(
              'Type',
              style: TextStyle(
                color: kGreyText,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 10),
            for (final t in _TransactionsScreenState._types)
              Padding(
                padding: const EdgeInsets.only(right: 3),
                child: ChoiceChip(
                  label: Text(capitalize(t)),
                  selected: t == typeFilter,
                  onSelected: (_) => onTypeChanged(t),
                  selectedColor: Colors.red.withValues(alpha: 0.20),
                  labelStyle: TextStyle(
                    color: t == typeFilter ? Colors.red.shade700 : kTextColor,
                    fontWeight: t == typeFilter
                        ? FontWeight.w700
                        : FontWeight.w500,
                    fontSize: 12.5,
                  ),
                  side: BorderSide(
                    color: t == typeFilter
                        ? Colors.red.shade700
                        : const Color(0xFF2A2E39),
                  ),
                  showCheckmark: false,
                  backgroundColor: kCardColor,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            const SizedBox(width: 12),
            Text(
              'Status',
              style: TextStyle(
                color: kGreyText,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 12),
            for (final s in _TransactionsScreenState._statuses)
              Padding(
                padding: const EdgeInsets.only(right: 3),
                child: ChoiceChip(
                  label: Text(capitalize(s)),
                  selected: s == statusFilter,
                  onSelected: (_) => onStatusChanged(s),
                  selectedColor: Colors.red.withValues(alpha: 0.20),
                  labelStyle: TextStyle(
                    color: s == statusFilter ? Colors.red.shade700 : kTextColor,
                    fontWeight: s == statusFilter
                        ? FontWeight.w700
                        : FontWeight.w500,
                    fontSize: 12.5,
                  ),
                  side: BorderSide(
                    color: s == statusFilter
                        ? Colors.red.shade700
                        : const Color(0xFF2A2E39),
                  ),
                  showCheckmark: false,
                  backgroundColor: kCardColor,
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TransactionCard extends StatelessWidget {
  const _TransactionCard({required this.tx, required this.onTap});

  final TransactionModel tx;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDeposit = tx.type == 'deposit';
    final iconColor = isDeposit
        ? const Color(0xFF26A69A)
        : const Color(0xFFEF5350);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(
            isDeposit ? Icons.south_west_rounded : Icons.north_east_rounded,
            color: iconColor,
            size: 22,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                isDeposit ? 'Deposit' : 'Withdraw',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            StatusBadge(tx.status),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${fmtAmount(tx.amount)} ${tx.currency}',
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 2),
              Text(
                '${tx.network} • ${fmtDateTime(tx.createdAt)}',
                style: const TextStyle(color: kGreyText, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TransactionDetailScreen extends StatelessWidget {
  const TransactionDetailScreen({super.key, required this.tx});

  final TransactionModel tx;

  @override
  Widget build(BuildContext context) {
    final isDeposit = tx.type == 'deposit';
    return Scaffold(
      appBar: AppBar(title: const Text('Transaction Details')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 24),
            decoration: BoxDecoration(
              color: kCardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF2A2E39)),
            ),
            child: Column(
              children: [
                Icon(
                  isDeposit
                      ? Icons.south_west_rounded
                      : Icons.north_east_rounded,
                  size: 40,
                  color: isDeposit
                      ? const Color(0xFF26A69A)
                      : const Color(0xFFEF5350),
                ),
                const SizedBox(height: 12),
                Text(
                  isDeposit ? 'Deposit' : 'Withdraw',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${fmtAmount(tx.amount)} ${tx.currency}',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                StatusBadge(tx.status),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kCardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF2A2E39)),
            ),
            child: Column(
              children: [
                SummaryRow(
                  label: 'Type',
                  value: isDeposit ? 'Deposit' : 'Withdraw',
                ),
                SummaryRow(label: 'Status', value: capitalize(tx.status)),
                SummaryRow(label: 'Currency', value: tx.currency),
                SummaryRow(label: 'Network', value: tx.network),
                SummaryRow(
                  label: 'Amount',
                  value: '${fmtAmount(tx.amount)} ${tx.currency}',
                ),
                SummaryRow(label: 'Created', value: fmtDateTime(tx.createdAt)),
                if (tx.updatedAt != null)
                  SummaryRow(
                    label: 'Last update',
                    value: fmtDateTime(tx.updatedAt!),
                  ),
                if (tx.destinationAddress != null &&
                    tx.destinationAddress!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const SummaryRow(label: 'Destination address', value: ''),
                  Padding(
                    padding: const EdgeInsets.only(left: 110),
                    child: SelectableText(
                      tx.destinationAddress!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.3,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
                if (tx.depositWalletAddress != null &&
                    tx.depositWalletAddress!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const SummaryRow(label: 'Receive address', value: ''),
                  Padding(
                    padding: const EdgeInsets.only(left: 110),
                    child: SelectableText(
                      tx.depositWalletAddress!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.3,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
                if (tx.adminNote != null && tx.adminNote!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const SummaryRow(label: 'Admin note', value: ''),
                  Padding(
                    padding: const EdgeInsets.only(left: 110),
                    child: Text(
                      tx.adminNote!,
                      style: const TextStyle(fontSize: 12.5, height: 1.3),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
