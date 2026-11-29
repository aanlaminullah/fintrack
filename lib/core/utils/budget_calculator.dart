import '../../domain/entities/category.dart';
import '../../domain/entities/category_budget_transfer.dart';
import '../../domain/entities/transaction.dart';
import '../../domain/entities/wallet_transfer.dart';

/// Aggregated budget and spending snapshot for one expense category.
class CategoryBudgetSummary {
  final Category category;
  final int baseBudget;
  final int transferIn;
  final int transferOut;
  final int effectiveBudget;
  final int activePeriodLimit;
  final int spent;
  final int monthlyOrAllSpent;
  final bool isWeeklyActive;

  const CategoryBudgetSummary({
    required this.category,
    required this.baseBudget,
    required this.transferIn,
    required this.transferOut,
    required this.effectiveBudget,
    required this.activePeriodLimit,
    required this.spent,
    required this.monthlyOrAllSpent,
    required this.isWeeklyActive,
  });

  int get remaining => activePeriodLimit - spent;
  bool get hasBudget => effectiveBudget > 0;
}

/// Summary of prior-month carryover and current-month wallet transfer effects.
class CarryoverSummary {
  final int rawCarryover;
  final int transferredOutAsCarryover;
  final int unsettledCarryover;
  final int regularTransferOutThisMonth;
  final String? settlementAction; // 'flex' | 'transfer' | 'parked' | null
  final bool isFlexCarryoverEnabled;

  const CarryoverSummary({
    required this.rawCarryover,
    required this.transferredOutAsCarryover,
    required this.unsettledCarryover,
    required this.regularTransferOutThisMonth,
    this.settlementAction,
    required this.isFlexCarryoverEnabled,
  });

  int get deficitCarryover => rawCarryover < 0 ? rawCarryover.abs() : 0;

  bool get shouldShowSettlementBanner =>
      unsettledCarryover > 0 && settlementAction == null;
}

/// Computed Flex Budget snapshot for the active wallet.
class FlexBudgetResult {
  final int limit;
  final int rawLimit;
  final int used;
  final int remaining;
  final double percentage;
  final int deficitCarryover;
  final int surplusCarryoverAdded;
  final int regularTransferOutDeduction;

  const FlexBudgetResult({
    required this.limit,
    required this.rawLimit,
    required this.used,
    required this.remaining,
    required this.percentage,
    required this.deficitCarryover,
    required this.surplusCarryoverAdded,
    required this.regularTransferOutDeduction,
  });
}

/// Pure calculation helpers for wallet balances, effective budgets, weekly limits, and carryover.
class BudgetCalculator {
  const BudgetCalculator._();

  static bool isSameMonth(DateTime date, DateTime reference) {
    return date.year == reference.year && date.month == reference.month;
  }

  static bool isInCurrentWeek(DateTime date, DateTime reference) {
    final startOfWeek = reference.subtract(Duration(days: reference.weekday - 1));
    final endOfWeek = startOfWeek.add(const Duration(days: 6));
    final start = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
    final end = DateTime(
      endOfWeek.year,
      endOfWeek.month,
      endOfWeek.day,
      23,
      59,
      59,
      999,
    );
    return !date.isBefore(start) && !date.isAfter(end);
  }

  /// Derives the weekly limit from a monthly budget, rounded down to the nearest 1,000.
  static int computeWeeklyLimit(int monthlyBudget, DateTime reference) {
    if (monthlyBudget <= 0) return 0;
    final daysInMonth = DateTime(reference.year, reference.month + 1, 0).day;
    final rawWeekly = (monthlyBudget / daysInMonth) * 7;
    return (rawWeekly / 1000).floor() * 1000;
  }

  /// Computes wallet net balance from transactions and inter-wallet transfers.
  static int computeSingleWalletBalance({
    required int walletId,
    required List<Transaction> transactions,
    required List<WalletTransfer> transfers,
  }) {
    int total = 0;
    for (final t in transactions) {
      if (t.type == 'income') {
        total += t.amount;
      } else if (t.type == 'expense') {
        total -= t.amount;
      }
    }
    for (final tr in transfers) {
      if (tr.toWalletId == walletId) total += tr.amount;
      if (tr.fromWalletId == walletId) total -= tr.amount;
    }
    return total;
  }

  /// Computes effective budgets and spending per expense category for a wallet,
  /// including period-scoped category budget transfers and incoming wallet transfers allocated to categories.
  static Map<int, CategoryBudgetSummary> computeEffectiveCategoryBudgets({
    int? walletId,
    required List<Category> categories,
    required List<Transaction> transactions,
    required List<CategoryBudgetTransfer> budgetTransfers,
    List<WalletTransfer> walletTransfers = const [],
    required bool isMonthlyWallet,
    required DateTime referenceDate,
    int? excludeTransactionId,
  }) {
    final Map<int, int> transferInMap = {};
    final Map<int, int> transferOutMap = {};

    for (final tr in budgetTransfers) {
      if (isMonthlyWallet && !isSameMonth(tr.date, referenceDate)) continue;
      transferInMap[tr.toCategoryId] =
          (transferInMap[tr.toCategoryId] ?? 0) + tr.amount;
      transferOutMap[tr.fromCategoryId] =
          (transferOutMap[tr.fromCategoryId] ?? 0) + tr.amount;
    }

    if (walletId != null) {
      for (final wt in walletTransfers) {
        if (wt.toWalletId != walletId ||
            wt.toBudgetMode != 'category' ||
            wt.toCategoryId == null) {
          continue;
        }
        if (isMonthlyWallet && !isSameMonth(wt.date, referenceDate)) continue;
        transferInMap[wt.toCategoryId!] =
            (transferInMap[wt.toCategoryId!] ?? 0) + wt.amount;
      }
    }

    final Map<int, CategoryBudgetSummary> result = {};
    for (final cat in categories) {
      if (cat.type != 'expense' || cat.id == null) continue;
      final catId = cat.id!;
      final tIn = transferInMap[catId] ?? 0;
      final tOut = transferOutMap[catId] ?? 0;
      final effective = cat.budget - tOut + tIn;
      final isWeeklyActive = isMonthlyWallet && cat.isWeekly;
      final activeLimit = isWeeklyActive
          ? computeWeeklyLimit(effective, referenceDate)
          : effective;

      int activeSpent = 0;
      int monthlyOrAllSpent = 0;

      for (final t in transactions) {
        if (t.type != 'expense' || t.categoryId != catId) continue;
        if (excludeTransactionId != null && t.id == excludeTransactionId) {
          continue;
        }
        final matchesMonthOrAll =
            !isMonthlyWallet || isSameMonth(t.date, referenceDate);
        if (matchesMonthOrAll) {
          monthlyOrAllSpent += t.amount;
        }

        final matchesActive = isWeeklyActive
            ? isInCurrentWeek(t.date, referenceDate)
            : matchesMonthOrAll;
        if (matchesActive) {
          activeSpent += t.amount;
        }
      }

      result[catId] = CategoryBudgetSummary(
        category: cat,
        baseBudget: cat.budget,
        transferIn: tIn,
        transferOut: tOut,
        effectiveBudget: effective,
        activePeriodLimit: activeLimit,
        spent: activeSpent,
        monthlyOrAllSpent: monthlyOrAllSpent,
        isWeeklyActive: isWeeklyActive,
      );
    }
    return result;
  }

  /// Computes prior-month balance carryover and current-month settlement status.
  static CarryoverSummary computeCarryover({
    required int walletId,
    required bool isMonthlyWallet,
    required List<Transaction> transactions,
    required List<WalletTransfer> walletTransfers,
    required DateTime referenceDate,
    String? settlementAction,
  }) {
    if (!isMonthlyWallet) {
      return const CarryoverSummary(
        rawCarryover: 0,
        transferredOutAsCarryover: 0,
        unsettledCarryover: 0,
        regularTransferOutThisMonth: 0,
        settlementAction: null,
        isFlexCarryoverEnabled: false,
      );
    }

    final startOfMonth = DateTime(referenceDate.year, referenceDate.month, 1);

    int priorIncome = 0;
    int priorExpense = 0;
    for (final t in transactions) {
      if (t.date.isBefore(startOfMonth)) {
        if (t.type == 'income') {
          priorIncome += t.amount;
        } else if (t.type == 'expense') {
          priorExpense += t.amount;
        }
      }
    }

    int priorTransferIn = 0;
    int priorTransferOut = 0;
    int transferredOutAsCarryover = 0;
    int regularTransferOutThisMonth = 0;

    for (final tr in walletTransfers) {
      if (tr.date.isBefore(startOfMonth)) {
        if (tr.toWalletId == walletId) priorTransferIn += tr.amount;
        if (tr.fromWalletId == walletId) priorTransferOut += tr.amount;
      } else if (isSameMonth(tr.date, referenceDate) &&
          tr.fromWalletId == walletId) {
        if (tr.isCarryoverSettlement) {
          transferredOutAsCarryover += tr.amount;
        } else {
          regularTransferOutThisMonth += tr.amount;
        }
      }
    }

    final rawCarryover =
        (priorIncome - priorExpense) + (priorTransferIn - priorTransferOut);
    final unsettled = rawCarryover > 0
        ? (rawCarryover - transferredOutAsCarryover).clamp(0, rawCarryover)
        : 0;

    return CarryoverSummary(
      rawCarryover: rawCarryover,
      transferredOutAsCarryover: transferredOutAsCarryover,
      unsettledCarryover: unsettled,
      regularTransferOutThisMonth: regularTransferOutThisMonth,
      settlementAction: settlementAction,
      isFlexCarryoverEnabled: settlementAction == 'flex' && unsettled > 0,
    );
  }

  /// Computes Flex Budget limit, usage, remaining balance, and deficit impact.
  static FlexBudgetResult computeFlexBudget({
    required int walletId,
    required List<Category> categories,
    required Map<int, CategoryBudgetSummary> budgetSummaries,
    required List<Transaction> transactions,
    required List<WalletTransfer> walletTransfers,
    required List<String> selectedIncomeIds,
    List<String> excludedTransferInIds = const [],
    required CarryoverSummary carryover,
    required DateTime referenceDate,
    int? excludeTransactionId,
  }) {
    final Map<int, Category> catMap = {
      for (final c in categories)
        if (c.id != null) c.id!: c,
    };

    int totalCheckedIncome = 0;
    for (final t in transactions) {
      if (t.type != 'income' || !isSameMonth(t.date, referenceDate)) continue;
      final catName = (catMap[t.categoryId]?.name ?? '').toLowerCase();
      final isGaji = catName.contains('gaji') || catName.contains('salary');
      if (isGaji || selectedIncomeIds.contains(t.id.toString())) {
        totalCheckedIncome += t.amount;
      }
    }

    for (final tr in walletTransfers) {
      if (tr.toWalletId != walletId || !isSameMonth(tr.date, referenceDate)) {
        continue;
      }
      if (tr.toBudgetMode == 'flex') {
        if (!excludedTransferInIds.contains(tr.id.toString())) {
          totalCheckedIncome += tr.amount;
        }
      } else if (tr.toBudgetMode == 'category' && tr.toCategoryId != null) {
        final targetSummary = budgetSummaries[tr.toCategoryId!];
        if (targetSummary != null && targetSummary.effectiveBudget > 0) {
          // Funds the category budget boost so Flex Budget is not penalized.
          totalCheckedIncome += tr.amount;
        }
      }
    }

    final surplusAdded = carryover.isFlexCarryoverEnabled
        ? carryover.unsettledCarryover
        : 0;
    totalCheckedIncome += surplusAdded;

    int totalFixedBudget = 0;
    final Set<int> budgetedCategoryIds = {};
    for (final summary in budgetSummaries.values) {
      if (summary.effectiveBudget > 0) {
        totalFixedBudget += summary.effectiveBudget;
        if (summary.category.id != null) {
          budgetedCategoryIds.add(summary.category.id!);
        }
      }
    }

    final rawLimit =
        totalCheckedIncome -
        totalFixedBudget -
        carryover.deficitCarryover -
        carryover.regularTransferOutThisMonth;
    final limit = rawLimit > 0 ? rawLimit : 0;

    int flexUsed = 0;
    for (final t in transactions) {
      if (t.type != 'expense' || !isSameMonth(t.date, referenceDate)) continue;
      if (excludeTransactionId != null && t.id == excludeTransactionId) {
        continue;
      }
      if (!budgetedCategoryIds.contains(t.categoryId)) {
        flexUsed += t.amount;
      }
    }

    final double percentage;
    if (limit == 0) {
      percentage = (flexUsed > 0 || rawLimit < 0) ? 1.0 : 0.0;
    } else {
      percentage = (flexUsed / limit).clamp(0.0, 1.0);
    }

    return FlexBudgetResult(
      limit: limit,
      rawLimit: rawLimit,
      used: flexUsed,
      remaining: rawLimit - flexUsed,
      percentage: percentage,
      deficitCarryover: carryover.deficitCarryover,
      surplusCarryoverAdded: surplusAdded,
      regularTransferOutDeduction: carryover.regularTransferOutThisMonth,
    );
  }
}
