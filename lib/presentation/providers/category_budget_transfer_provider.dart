import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/utils/budget_calculator.dart';
import '../../data/datasources/local/database_helper.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/category_budget_transfer.dart';
import 'auto_backup_provider.dart';
import 'category_provider.dart';
import 'transaction_provider.dart';
import 'wallet_provider.dart';
import 'wallet_transfer_provider.dart';

final categoryBudgetTransferListProvider =
    AsyncNotifierProvider<
      CategoryBudgetTransferListNotifier,
      List<CategoryBudgetTransfer>
    >(() {
      return CategoryBudgetTransferListNotifier();
    });

class CategoryBudgetTransferListNotifier
    extends AsyncNotifier<List<CategoryBudgetTransfer>> {
  @override
  Future<List<CategoryBudgetTransfer>> build() async {
    final currentWallet = ref.watch(selectedWalletProvider);
    if (currentWallet == null || currentWallet.id == null) return [];
    return _fetchTransfers(currentWallet.id!);
  }

  Future<List<CategoryBudgetTransfer>> _fetchTransfers(int walletId) async {
    final db = await DatabaseHelper.instance.database;
    final result = await db.rawQuery(
      '''
      SELECT cbt.id, cbt.wallet_id, cbt.from_category_id, cbt.to_category_id,
             cbt.amount, cbt.date, cbt.note,
             cf.name AS from_name, cf.icon AS from_icon, cf.color AS from_color,
             cf.type AS from_type, cf.budget AS from_budget, cf.is_weekly AS from_is_weekly,
             ct.name AS to_name, ct.icon AS to_icon, ct.color AS to_color,
             ct.type AS to_type, ct.budget AS to_budget, ct.is_weekly AS to_is_weekly
      FROM category_budget_transfers cbt
      LEFT JOIN categories cf ON cbt.from_category_id = cf.id
      LEFT JOIN categories ct ON cbt.to_category_id = ct.id
      WHERE cbt.wallet_id = ?
      ORDER BY cbt.date DESC, cbt.id DESC
    ''',
      [walletId],
    );

    return result.map((row) {
      return CategoryBudgetTransfer(
        id: row['id'] as int,
        walletId: row['wallet_id'] as int,
        fromCategoryId: row['from_category_id'] as int,
        toCategoryId: row['to_category_id'] as int,
        amount: row['amount'] as int,
        date: DateTime.parse(row['date'] as String),
        note: row['note'] as String?,
        fromCategory: row['from_name'] != null
            ? Category(
                id: row['from_category_id'] as int,
                name: row['from_name'] as String,
                icon: row['from_icon'] as String,
                color: row['from_color'] as int,
                type: row['from_type'] as String,
                budget: (row['from_budget'] as int?) ?? 0,
                isWeekly: (row['from_is_weekly'] ?? 0) == 1,
              )
            : null,
        toCategory: row['to_name'] != null
            ? Category(
                id: row['to_category_id'] as int,
                name: row['to_name'] as String,
                icon: row['to_icon'] as String,
                color: row['to_color'] as int,
                type: row['to_type'] as String,
                budget: (row['to_budget'] as int?) ?? 0,
                isWeekly: (row['to_is_weekly'] ?? 0) == 1,
              )
            : null,
      );
    }).toList();
  }

  Future<void> addTransfer({
    required int fromCategoryId,
    required int toCategoryId,
    required int amount,
    required DateTime date,
    String? note,
  }) async {
    final currentWallet = ref.read(selectedWalletProvider);
    if (currentWallet == null || currentWallet.id == null) return;
    if (fromCategoryId == toCategoryId) {
      throw ArgumentError('Kategori asal dan tujuan tidak boleh sama');
    }
    if (amount <= 0) {
      throw ArgumentError('Nominal transfer anggaran harus lebih dari 0');
    }

    final db = await DatabaseHelper.instance.database;
    await db.insert('category_budget_transfers', {
      'wallet_id': currentWallet.id!,
      'from_category_id': fromCategoryId,
      'to_category_id': toCategoryId,
      'amount': amount,
      'date': date.toIso8601String(),
      'note': note,
    });

    state = AsyncValue.data(await _fetchTransfers(currentWallet.id!));
    ref.read(autoBackupProvider.notifier).recordTransactionActivity();
  }

  Future<void> deleteTransfer(int id) async {
    final currentWallet = ref.read(selectedWalletProvider);
    if (currentWallet == null || currentWallet.id == null) return;

    final db = await DatabaseHelper.instance.database;
    await db.delete(
      'category_budget_transfers',
      where: 'id = ?',
      whereArgs: [id],
    );

    state = AsyncValue.data(await _fetchTransfers(currentWallet.id!));
    ref.read(autoBackupProvider.notifier).recordTransactionActivity();
  }
}

/// Centralized effective budget & active-period spending map for all expense categories in the active wallet.
final effectiveCategoryBudgetsProvider =
    Provider.autoDispose<Map<int, CategoryBudgetSummary>>((ref) {
      final currentWallet = ref.watch(selectedWalletProvider);
      final categories = (ref.watch(categoryListProvider).value ?? [])
          .cast<Category>()
          .toList();
      final transactions = ref.watch(transactionListProvider).value ?? [];
      final transfers =
          ref.watch(categoryBudgetTransferListProvider).value ?? [];
      final walletTransfers = ref.watch(walletTransferListProvider).value ?? [];

      return BudgetCalculator.computeEffectiveCategoryBudgets(
        walletId: currentWallet?.id,
        categories: categories,
        transactions: transactions,
        budgetTransfers: transfers,
        walletTransfers: walletTransfers,
        isMonthlyWallet: currentWallet?.isMonthly ?? true,
        referenceDate: DateTime.now(),
      );
    });
