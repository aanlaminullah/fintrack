import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/utils/budget_calculator.dart';
import '../../data/datasources/local/database_helper.dart';
import '../../domain/entities/carryover_settlement.dart';
import 'transaction_provider.dart';
import 'wallet_provider.dart';
import 'wallet_transfer_provider.dart';

final carryoverSettlementProvider =
    AsyncNotifierProvider<CarryoverSettlementNotifier, CarryoverSettlement?>(
      CarryoverSettlementNotifier.new,
    );

class CarryoverSettlementNotifier extends AsyncNotifier<CarryoverSettlement?> {
  @override
  Future<CarryoverSettlement?> build() async {
    final currentWallet = ref.watch(selectedWalletProvider);
    if (currentWallet == null || currentWallet.id == null) return null;
    final now = DateTime.now();
    return _fetchForPeriod(currentWallet.id!, now.year, now.month);
  }

  Future<CarryoverSettlement?> _fetchForPeriod(
    int walletId,
    int year,
    int month,
  ) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      'carryover_settlements',
      where: 'wallet_id = ? AND year = ? AND month = ?',
      whereArgs: [walletId, year, month],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return CarryoverSettlement(
      id: row['id'] as int,
      walletId: row['wallet_id'] as int,
      year: row['year'] as int,
      month: row['month'] as int,
      action: row['action'] as String,
      amount: row['amount'] as int,
      walletTransferId: row['wallet_transfer_id'] as int?,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  Future<void> _upsertAction({
    required String action,
    required int amount,
    int? walletTransferId,
  }) async {
    final currentWallet = ref.read(selectedWalletProvider);
    if (currentWallet == null || currentWallet.id == null) return;
    final now = DateTime.now();
    final db = await DatabaseHelper.instance.database;

    await db.delete(
      'carryover_settlements',
      where: 'wallet_id = ? AND year = ? AND month = ? AND action != ?',
      whereArgs: [currentWallet.id!, now.year, now.month, 'transfer'],
    );

    if (action != 'transfer') {
      await db.insert('carryover_settlements', {
        'wallet_id': currentWallet.id!,
        'year': now.year,
        'month': now.month,
        'action': action,
        'amount': amount,
        'wallet_transfer_id': null,
        'created_at': now.toIso8601String(),
      });
    } else {
      await db.insert('carryover_settlements', {
        'wallet_id': currentWallet.id!,
        'year': now.year,
        'month': now.month,
        'action': 'transfer',
        'amount': amount,
        'wallet_transfer_id': walletTransferId,
        'created_at': now.toIso8601String(),
      });
    }

    state = AsyncValue.data(
      await _fetchForPeriod(currentWallet.id!, now.year, now.month),
    );
  }

  Future<void> settleAsFlex(int amount) async {
    await _upsertAction(action: 'flex', amount: amount);
  }

  Future<void> settleAsParked(int amount) async {
    await _upsertAction(action: 'parked', amount: amount);
  }

  Future<void> clearSettlementForCurrentMonth() async {
    final currentWallet = ref.read(selectedWalletProvider);
    if (currentWallet == null || currentWallet.id == null) return;
    final now = DateTime.now();
    final db = await DatabaseHelper.instance.database;
    await db.delete(
      'carryover_settlements',
      where: 'wallet_id = ? AND year = ? AND month = ? AND action != ?',
      whereArgs: [currentWallet.id!, now.year, now.month, 'transfer'],
    );
    state = AsyncValue.data(
      await _fetchForPeriod(currentWallet.id!, now.year, now.month),
    );
  }

  Future<void> recordTransferSettlement({
    required int amount,
    required int walletTransferId,
  }) async {
    await _upsertAction(
      action: 'transfer',
      amount: amount,
      walletTransferId: walletTransferId,
    );
  }
}

/// Computes prior-month balance carryover and settlement state for the selected wallet.
final walletCarryoverProvider = Provider.autoDispose<CarryoverSummary>((ref) {
  final currentWallet = ref.watch(selectedWalletProvider);
  if (currentWallet == null || currentWallet.id == null) {
    return const CarryoverSummary(
      rawCarryover: 0,
      transferredOutAsCarryover: 0,
      unsettledCarryover: 0,
      regularTransferOutThisMonth: 0,
      isFlexCarryoverEnabled: false,
    );
  }

  final transactions = ref.watch(transactionListProvider).value ?? [];
  final walletTransfers = ref.watch(walletTransferListProvider).value ?? [];
  final settlement = ref.watch(carryoverSettlementProvider).value;

  return BudgetCalculator.computeCarryover(
    walletId: currentWallet.id!,
    isMonthlyWallet: currentWallet.isMonthly,
    transactions: transactions,
    walletTransfers: walletTransfers,
    referenceDate: DateTime.now(),
    settlementAction: settlement?.action,
  );
});
