import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/budget_calculator.dart';
import '../../domain/entities/category.dart';
import 'carryover_provider.dart';
import 'category_budget_transfer_provider.dart';
import 'category_provider.dart';
import 'transaction_provider.dart';
import 'wallet_provider.dart';
import 'wallet_transfer_provider.dart';

// --- 1. NOTIFIER UNTUK MENYIMPAN SETTING ID TRANSAKSI PEMASUKAN ---
class FlexIncomeSettingsNotifier extends Notifier<List<String>> {
  static const _key = 'flex_income_trx_ids';

  @override
  List<String> build() {
    _loadPreferences();
    return [];
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIds = prefs.getStringList(_key) ?? [];
    state = savedIds;
  }

  Future<void> toggleSource(String transactionId) async {
    final prefs = await SharedPreferences.getInstance();
    final currentList = List<String>.from(state);

    if (currentList.contains(transactionId)) {
      currentList.remove(transactionId);
    } else {
      currentList.add(transactionId);
    }

    await prefs.setStringList(_key, currentList);
    state = currentList;
  }

  Future<void> setAll(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, ids);
    state = ids;
  }
}

final flexIncomeSettingsProvider =
    NotifierProvider<FlexIncomeSettingsNotifier, List<String>>(
      FlexIncomeSettingsNotifier.new,
    );

// --- 1B. NOTIFIER UNTUK TRANSFER MASUK WALLET YANG DIKECUALIKAN DARI FLEX (OPT-OUT) ---
class FlexTransferInExclusionNotifier extends Notifier<List<String>> {
  static const _key = 'flex_excluded_wallet_transfer_in_ids';

  @override
  List<String> build() {
    _loadPreferences();
    return [];
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIds = prefs.getStringList(_key) ?? [];
    state = savedIds;
  }

  Future<void> setIncluded(String transferId, bool include) async {
    final prefs = await SharedPreferences.getInstance();
    final currentList = List<String>.from(state);

    if (include) {
      currentList.remove(transferId);
    } else if (!currentList.contains(transferId)) {
      currentList.add(transferId);
    }

    await prefs.setStringList(_key, currentList);
    state = currentList;
  }
}

final flexExcludedTransferInProvider =
    NotifierProvider<FlexTransferInExclusionNotifier, List<String>>(
      FlexTransferInExclusionNotifier.new,
    );

// --- 2. MODEL DATA HASIL KALKULASI FLEX ---
class FlexBudgetState {
  final int limit;
  final int rawLimit;
  final int used;
  final int remaining;
  final double percentage;
  final int deficitCarryover;
  final int surplusCarryoverAdded;
  final int regularTransferOutDeduction;

  const FlexBudgetState({
    required this.limit,
    required this.rawLimit,
    required this.used,
    required this.remaining,
    required this.percentage,
    this.deficitCarryover = 0,
    this.surplusCarryoverAdded = 0,
    this.regularTransferOutDeduction = 0,
  });
}

// --- 3. PROVIDER KALKULASI UTAMA ---
final flexBudgetCalculationProvider = Provider.autoDispose<FlexBudgetState>((
  ref,
) {
  final currentWallet = ref.watch(selectedWalletProvider);
  if (currentWallet == null || currentWallet.id == null) {
    return const FlexBudgetState(
      limit: 0,
      rawLimit: 0,
      used: 0,
      remaining: 0,
      percentage: 0.0,
    );
  }

  final allTransactions = ref.watch(transactionListProvider).value ?? [];
  final allCategories = (ref.watch(categoryListProvider).value ?? [])
      .cast<Category>()
      .toList();
  final budgetSummaries = ref.watch(effectiveCategoryBudgetsProvider);
  final walletTransfers = ref.watch(walletTransferListProvider).value ?? [];
  final selectedTrxIds = ref.watch(flexIncomeSettingsProvider);
  final excludedTransferInIds = ref.watch(flexExcludedTransferInProvider);
  final carryover = ref.watch(walletCarryoverProvider);

  final result = BudgetCalculator.computeFlexBudget(
    walletId: currentWallet.id!,
    categories: allCategories,
    budgetSummaries: budgetSummaries,
    transactions: allTransactions,
    walletTransfers: walletTransfers,
    selectedIncomeIds: selectedTrxIds,
    excludedTransferInIds: excludedTransferInIds,
    carryover: carryover,
    referenceDate: DateTime.now(),
  );

  return FlexBudgetState(
    limit: result.limit,
    rawLimit: result.rawLimit,
    used: result.used,
    remaining: result.remaining,
    percentage: result.percentage,
    deficitCarryover: result.deficitCarryover,
    surplusCarryoverAdded: result.surplusCarryoverAdded,
    regularTransferOutDeduction: result.regularTransferOutDeduction,
  );
});
