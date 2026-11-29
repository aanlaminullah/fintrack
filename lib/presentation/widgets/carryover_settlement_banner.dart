import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/utils/currency_formatter.dart';
import '../pages/wallet_transfer_page.dart';
import '../providers/carryover_provider.dart';
import '../providers/wallet_provider.dart';

/// Displays an actionable settlement card when a monthly wallet has unsettled prior-month surplus.
class CarryoverSettlementBanner extends ConsumerWidget {
  const CarryoverSettlementBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final carryover = ref.watch(walletCarryoverProvider);
    final currentWallet = ref.watch(selectedWalletProvider);

    if (currentWallet == null || !carryover.shouldShowSettlementBanner) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.teal.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.teal.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.teal.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.savings_outlined,
                  color: Colors.teal,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sisa Saldo Bulan Lalu',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Colors.teal,
                      ),
                    ),
                    Text(
                      'Tersisa ${formatRupiah(carryover.unsettledCarryover)} yang belum dialokasikan.',
                      style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () async {
                  await ref
                      .read(carryoverSettlementProvider.notifier)
                      .settleAsFlex(carryover.unsettledCarryover);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Sisa saldo bulan lalu ditambahkan ke Flex Budget!',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.auto_awesome, size: 16),
                label: const Text(
                  'Masuk Flex Budget',
                  style: TextStyle(fontSize: 12),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => WalletTransferPage(
                        initialFromWallet: currentWallet,
                        initialAmount: carryover.unsettledCarryover,
                        initialNote: 'Sisa saldo bulan lalu',
                        isCarryoverSettlement: true,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.compare_arrows, size: 16),
                label: const Text(
                  'Pindah ke Wallet Lain',
                  style: TextStyle(fontSize: 12),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.indigo,
                  side: BorderSide(color: Colors.indigo.withValues(alpha: 0.4)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
              ),
              TextButton(
                onPressed: () async {
                  await ref
                      .read(carryoverSettlementProvider.notifier)
                      .settleAsParked(carryover.unsettledCarryover);
                },
                child: Text(
                  'Abaikan Bulan Ini',
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
