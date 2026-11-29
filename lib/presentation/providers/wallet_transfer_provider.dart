import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/datasources/local/database_helper.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/funding_source.dart';
import '../../domain/entities/wallet.dart';
import '../../domain/entities/wallet_transfer.dart';
import 'auto_backup_provider.dart';
import 'funding_source_provider.dart';
import 'transaction_provider.dart';
import 'wallet_provider.dart';

final walletTransferListProvider =
    AsyncNotifierProvider<WalletTransferListNotifier, List<WalletTransfer>>(() {
      return WalletTransferListNotifier();
    });

class WalletTransferListNotifier extends AsyncNotifier<List<WalletTransfer>> {
  @override
  Future<List<WalletTransfer>> build() async {
    return _fetchTransfers();
  }

  Future<List<WalletTransfer>> _fetchTransfers() async {
    final db = await DatabaseHelper.instance.database;
    final result = await db.rawQuery('''
      SELECT wt.id, wt.from_wallet_id, wt.to_wallet_id,
             wt.from_funding_source_id, wt.to_funding_source_id,
             wt.amount, wt.date, wt.note, wt.is_carryover_settlement,
             wt.to_budget_mode, wt.to_category_id,
             wf.name AS from_wallet_name, wf.is_monthly AS from_wallet_monthly, wf.is_active AS from_wallet_active,
             wt_to.name AS to_wallet_name, wt_to.is_monthly AS to_wallet_monthly, wt_to.is_active AS to_wallet_active,
             fs_from.name AS from_source_name,
             fs_to.name AS to_source_name,
             ct.name AS to_cat_name, ct.icon AS to_cat_icon, ct.color AS to_cat_color,
             ct.type AS to_cat_type, ct.budget AS to_cat_budget, ct.is_weekly AS to_cat_is_weekly
      FROM wallet_transfers wt
      LEFT JOIN wallets wf ON wt.from_wallet_id = wf.id
      LEFT JOIN wallets wt_to ON wt.to_wallet_id = wt_to.id
      LEFT JOIN funding_sources fs_from ON wt.from_funding_source_id = fs_from.id
      LEFT JOIN funding_sources fs_to ON wt.to_funding_source_id = fs_to.id
      LEFT JOIN categories ct ON wt.to_category_id = ct.id
      ORDER BY wt.date DESC, wt.id DESC
    ''');

    return result.map((row) {
      return WalletTransfer(
        id: row['id'] as int,
        fromWalletId: row['from_wallet_id'] as int,
        toWalletId: row['to_wallet_id'] as int,
        fromFundingSourceId: row['from_funding_source_id'] as int?,
        toFundingSourceId: row['to_funding_source_id'] as int?,
        amount: row['amount'] as int,
        date: DateTime.parse(row['date'] as String),
        note: row['note'] as String?,
        isCarryoverSettlement: (row['is_carryover_settlement'] ?? 0) == 1,
        toBudgetMode: (row['to_budget_mode'] as String?) ?? 'flex',
        toCategoryId: row['to_category_id'] as int?,
        fromWallet: row['from_wallet_name'] != null
            ? Wallet(
                id: row['from_wallet_id'] as int,
                name: row['from_wallet_name'] as String,
                isMonthly: (row['from_wallet_monthly'] ?? 1) == 1,
                isActive: (row['from_wallet_active'] ?? 1) == 1,
              )
            : null,
        toWallet: row['to_wallet_name'] != null
            ? Wallet(
                id: row['to_wallet_id'] as int,
                name: row['to_wallet_name'] as String,
                isMonthly: (row['to_wallet_monthly'] ?? 1) == 1,
                isActive: (row['to_wallet_active'] ?? 1) == 1,
              )
            : null,
        fromFundingSource: row['from_source_name'] != null
            ? FundingSource(
                id: row['from_funding_source_id'] as int,
                name: row['from_source_name'] as String,
              )
            : null,
        toFundingSource: row['to_source_name'] != null
            ? FundingSource(
                id: row['to_funding_source_id'] as int,
                name: row['to_source_name'] as String,
              )
            : null,
        toCategory: row['to_cat_name'] != null && row['to_category_id'] != null
            ? Category(
                id: row['to_category_id'] as int,
                name: row['to_cat_name'] as String,
                icon: row['to_cat_icon'] as String,
                color: row['to_cat_color'] as int,
                type: row['to_cat_type'] as String,
                budget: (row['to_cat_budget'] as int?) ?? 0,
                isWeekly: (row['to_cat_is_weekly'] ?? 0) == 1,
              )
            : null,
      );
    }).toList();
  }

  /// Inserts a new inter-wallet transfer and returns its row ID.
  Future<int> addTransfer({
    required int fromWalletId,
    required int toWalletId,
    int? fromFundingSourceId,
    int? toFundingSourceId,
    required int amount,
    required DateTime date,
    String? note,
    bool isCarryoverSettlement = false,
    String toBudgetMode = 'flex',
    int? toCategoryId,
  }) async {
    if (fromWalletId == toWalletId) {
      throw ArgumentError('Wallet asal dan tujuan tidak boleh sama');
    }
    if (amount <= 0) {
      throw ArgumentError('Nominal transfer harus lebih dari 0');
    }

    final db = await DatabaseHelper.instance.database;
    final id = await db.insert('wallet_transfers', {
      'from_wallet_id': fromWalletId,
      'to_wallet_id': toWalletId,
      'from_funding_source_id': fromFundingSourceId,
      'to_funding_source_id': toFundingSourceId,
      'amount': amount,
      'date': date.toIso8601String(),
      'note': note,
      'is_carryover_settlement': isCarryoverSettlement ? 1 : 0,
      'to_budget_mode': toBudgetMode,
      'to_category_id': toBudgetMode == 'category' ? toCategoryId : null,
    });

    state = AsyncValue.data(await _fetchTransfers());
    ref.invalidate(walletBalancesProvider);
    ref.invalidate(dashboardSummaryProvider);
    ref.invalidate(fundingSourceBalancesProvider);
    ref.read(autoBackupProvider.notifier).recordTransactionActivity();
    return id;
  }

  Future<void> updateTransfer({
    required int id,
    required int fromWalletId,
    required int toWalletId,
    int? fromFundingSourceId,
    int? toFundingSourceId,
    required int amount,
    required DateTime date,
    String? note,
    bool isCarryoverSettlement = false,
    String toBudgetMode = 'flex',
    int? toCategoryId,
  }) async {
    if (fromWalletId == toWalletId) {
      throw ArgumentError('Wallet asal dan tujuan tidak boleh sama');
    }
    if (amount <= 0) {
      throw ArgumentError('Nominal transfer harus lebih dari 0');
    }

    final db = await DatabaseHelper.instance.database;
    await db.update(
      'wallet_transfers',
      {
        'from_wallet_id': fromWalletId,
        'to_wallet_id': toWalletId,
        'from_funding_source_id': fromFundingSourceId,
        'to_funding_source_id': toFundingSourceId,
        'amount': amount,
        'date': date.toIso8601String(),
        'note': note,
        'is_carryover_settlement': isCarryoverSettlement ? 1 : 0,
        'to_budget_mode': toBudgetMode,
        'to_category_id': toBudgetMode == 'category' ? toCategoryId : null,
      },
      where: 'id = ?',
      whereArgs: [id],
    );

    if (isCarryoverSettlement) {
      await db.update(
        'carryover_settlements',
        {'amount': amount},
        where: 'wallet_transfer_id = ?',
        whereArgs: [id],
      );
    }

    state = AsyncValue.data(await _fetchTransfers());
    ref.invalidate(walletBalancesProvider);
    ref.invalidate(dashboardSummaryProvider);
    ref.invalidate(fundingSourceBalancesProvider);
    ref.read(autoBackupProvider.notifier).recordTransactionActivity();
  }

  Future<void> deleteTransfer(int id) async {
    final db = await DatabaseHelper.instance.database;
    await db.delete('wallet_transfers', where: 'id = ?', whereArgs: [id]);

    state = AsyncValue.data(await _fetchTransfers());
    ref.invalidate(walletBalancesProvider);
    ref.invalidate(dashboardSummaryProvider);
    ref.invalidate(fundingSourceBalancesProvider);
    ref.read(autoBackupProvider.notifier).recordTransactionActivity();
  }
}
