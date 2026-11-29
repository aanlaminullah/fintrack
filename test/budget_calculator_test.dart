import 'package:fintrack/core/utils/budget_calculator.dart';
import 'package:fintrack/domain/entities/category.dart';
import 'package:fintrack/domain/entities/category_budget_transfer.dart';
import 'package:fintrack/domain/entities/transaction.dart';
import 'package:fintrack/domain/entities/wallet_transfer.dart';
// ignore: depend_on_referenced_packages
import 'package:test/test.dart';

void main() {
  group('BudgetCalculator - Fitur 1 (Wallet Balances)', () {
    test('calculates wallet balance including incoming and outgoing transfers', () {
      final txs = [
        Transaction(
          id: 1,
          title: 'Gaji',
          amount: 5000000,
          type: 'income',
          categoryId: 5,
          date: DateTime(2026, 11, 1),
          fundingSourceId: 1,
        ),
        Transaction(
          id: 2,
          title: 'Makan',
          amount: 1000000,
          type: 'expense',
          categoryId: 1,
          date: DateTime(2026, 11, 5),
          fundingSourceId: 1,
        ),
      ];
      final transfers = [
        WalletTransfer(
          id: 1,
          fromWalletId: 1,
          toWalletId: 2,
          amount: 500000,
          date: DateTime(2026, 11, 10),
        ),
        WalletTransfer(
          id: 2,
          fromWalletId: 3,
          toWalletId: 1,
          amount: 200000,
          date: DateTime(2026, 11, 12),
        ),
      ];

      final wallet1Balance = BudgetCalculator.computeSingleWalletBalance(
        walletId: 1,
        transactions: txs,
        transfers: transfers,
      );
      final wallet2Balance = BudgetCalculator.computeSingleWalletBalance(
        walletId: 2,
        transactions: const [],
        transfers: transfers,
      );

      expect(wallet1Balance, 3700000);
      expect(wallet2Balance, 500000);
    });
  });

  group('BudgetCalculator - Fitur 2 (Category Budget Transfers & Weekly)', () {
    const bensin = Category(
      id: 1,
      name: 'Bensin',
      icon: 'local_gas_station',
      color: 0xFF64B5F6,
      type: 'expense',
      budget: 400000,
      isWeekly: false,
    );
    const makan = Category(
      id: 2,
      name: 'Makan',
      icon: 'fastfood',
      color: 0xFFE57373,
      type: 'expense',
      budget: 800000,
      isWeekly: false,
    );
    const snackMingguan = Category(
      id: 3,
      name: 'Snack',
      icon: 'cookie',
      color: 0xFFFFD54F,
      type: 'expense',
      budget: 200000,
      isWeekly: true,
    );

    test('applies category budget transfer only in its month for monthly wallets and resets next month', () {
      final budgetTransfers = [
        CategoryBudgetTransfer(
          id: 1,
          walletId: 1,
          fromCategoryId: 1,
          toCategoryId: 2,
          amount: 70000,
          date: DateTime(2026, 11, 29),
          note: 'Sisa bensin ke makan',
        ),
      ];

      final novSummaries = BudgetCalculator.computeEffectiveCategoryBudgets(
        categories: const [bensin, makan],
        transactions: const [],
        budgetTransfers: budgetTransfers,
        isMonthlyWallet: true,
        referenceDate: DateTime(2026, 11, 29),
      );

      expect(novSummaries[1]!.effectiveBudget, 330000);
      expect(novSummaries[2]!.effectiveBudget, 870000);

      // Next month (December 2026): automatically resets to base budgets!
      final decSummaries = BudgetCalculator.computeEffectiveCategoryBudgets(
        categories: const [bensin, makan],
        transactions: const [],
        budgetTransfers: budgetTransfers,
        isMonthlyWallet: true,
        referenceDate: DateTime(2026, 12, 1),
      );

      expect(decSummaries[1]!.effectiveBudget, 400000);
      expect(decSummaries[2]!.effectiveBudget, 800000);
    });

    test('accumulates category budget transfers across months for non-monthly wallets', () {
      final budgetTransfers = [
        CategoryBudgetTransfer(
          id: 1,
          walletId: 2,
          fromCategoryId: 1,
          toCategoryId: 2,
          amount: 50000,
          date: DateTime(2026, 10, 15),
        ),
      ];

      final novSummaries = BudgetCalculator.computeEffectiveCategoryBudgets(
        categories: const [bensin, makan],
        transactions: const [],
        budgetTransfers: budgetTransfers,
        isMonthlyWallet: false,
        referenceDate: DateTime(2026, 11, 29),
      );

      expect(novSummaries[1]!.effectiveBudget, 350000);
      expect(novSummaries[2]!.effectiveBudget, 850000);
    });

    test('computes weekly active limit and weekly spent accurately and supports edit exclusion', () {
      // Nov 2026 has 30 days. Reference: Sunday Nov 29, 2026 (week: Mon Nov 23 - Sun Nov 29).
      // ((200000 / 30) * 7 / 1000).floor() * 1000 = 46000
      final refDate = DateTime(2026, 11, 29);
      final txs = [
        // Earlier week in Nov (should NOT count toward current week spent)
        Transaction(
          id: 10,
          title: 'Snack minggu lalu',
          amount: 40000,
          type: 'expense',
          categoryId: 3,
          date: DateTime(2026, 11, 10),
          fundingSourceId: 1,
        ),
        // Current week in Nov (counts toward current week spent)
        Transaction(
          id: 11,
          title: 'Snack minggu ini',
          amount: 30000,
          type: 'expense',
          categoryId: 3,
          date: DateTime(2026, 11, 25),
          fundingSourceId: 1,
        ),
      ];

      final summaries = BudgetCalculator.computeEffectiveCategoryBudgets(
        categories: const [snackMingguan],
        transactions: txs,
        budgetTransfers: const [],
        isMonthlyWallet: true,
        referenceDate: refDate,
      );

      final snackSummary = summaries[3]!;
      expect(snackSummary.isWeeklyActive, isTrue);
      expect(snackSummary.activePeriodLimit, 46000);
      expect(snackSummary.spent, 30000);
      expect(snackSummary.remaining, 16000);
      expect(snackSummary.monthlyOrAllSpent, 70000);

      // Edit mode exclusion
      final editSummaries = BudgetCalculator.computeEffectiveCategoryBudgets(
        categories: const [snackMingguan],
        transactions: txs,
        budgetTransfers: const [],
        isMonthlyWallet: true,
        referenceDate: refDate,
        excludeTransactionId: 11,
      );
      expect(editSummaries[3]!.spent, 0);
      expect(editSummaries[3]!.remaining, 46000);
    });
  });

  group('BudgetCalculator - Fitur 3 (Carryover Settlement & Deficit Rollover)', () {
    const gajiCat = Category(
      id: 10,
      name: 'Gaji',
      icon: 'attach_money',
      color: 0xFF81C784,
      type: 'income',
    );
    const makanCat = Category(
      id: 1,
      name: 'Makan',
      icon: 'fastfood',
      color: 0xFFE57373,
      type: 'expense',
      budget: 1000000,
    );
    const belanjaCat = Category(
      id: 2,
      name: 'Belanja',
      icon: 'shopping_cart',
      color: 0xFFFFD54F,
      type: 'expense',
      budget: 0,
    );

    final refDate = DateTime(2026, 11, 15);

    test('surplus carryover of 50.000 adds to Flex Budget when settled as flex and clears when transferred', () {
      final txs = [
        // Prior month: income 1.050.000, expense 1.000.000 -> +50.000 carryover
        Transaction(
          id: 1,
          title: 'Gaji Okt',
          amount: 1050000,
          type: 'income',
          categoryId: 10,
          date: DateTime(2026, 10, 5),
          fundingSourceId: 1,
        ),
        Transaction(
          id: 2,
          title: 'Makan Okt',
          amount: 1000000,
          type: 'expense',
          categoryId: 1,
          date: DateTime(2026, 10, 20),
          fundingSourceId: 1,
        ),
        // Current month: Gaji 1.500.000, Belanja (Flex) 200.000
        Transaction(
          id: 3,
          title: 'Gaji Nov',
          amount: 1500000,
          type: 'income',
          categoryId: 10,
          date: DateTime(2026, 11, 1),
          fundingSourceId: 1,
        ),
        Transaction(
          id: 4,
          title: 'Belanja Nov',
          amount: 200000,
          type: 'expense',
          categoryId: 2,
          date: DateTime(2026, 11, 5),
          fundingSourceId: 1,
        ),
      ];

      final summaries = BudgetCalculator.computeEffectiveCategoryBudgets(
        categories: const [gajiCat, makanCat, belanjaCat],
        transactions: txs,
        budgetTransfers: const [],
        isMonthlyWallet: true,
        referenceDate: refDate,
      );

      // 1. Unsettled carryover
      final unsettledCarryover = BudgetCalculator.computeCarryover(
        walletId: 1,
        isMonthlyWallet: true,
        transactions: txs,
        walletTransfers: const [],
        referenceDate: refDate,
        settlementAction: null,
      );
      expect(unsettledCarryover.rawCarryover, 50000);
      expect(unsettledCarryover.unsettledCarryover, 50000);
      expect(unsettledCarryover.shouldShowSettlementBanner, isTrue);

      final flexWithoutCarryover = BudgetCalculator.computeFlexBudget(
        walletId: 1,
        categories: const [gajiCat, makanCat, belanjaCat],
        budgetSummaries: summaries,
        transactions: txs,
        walletTransfers: const [],
        selectedIncomeIds: const [],
        excludedTransferInIds: const [],
        carryover: unsettledCarryover,
        referenceDate: refDate,
      );
      expect(flexWithoutCarryover.limit, 500000);
      expect(flexWithoutCarryover.remaining, 300000);

      // 2. Settled as 'flex' -> Flex limit increases by 50.000
      final flexCarryover = BudgetCalculator.computeCarryover(
        walletId: 1,
        isMonthlyWallet: true,
        transactions: txs,
        walletTransfers: const [],
        referenceDate: refDate,
        settlementAction: 'flex',
      );
      final flexWithCarryover = BudgetCalculator.computeFlexBudget(
        walletId: 1,
        categories: const [gajiCat, makanCat, belanjaCat],
        budgetSummaries: summaries,
        transactions: txs,
        walletTransfers: const [],
        selectedIncomeIds: const [],
        excludedTransferInIds: const [],
        carryover: flexCarryover,
        referenceDate: refDate,
      );
      expect(flexWithCarryover.surplusCarryoverAdded, 50000);
      expect(flexWithCarryover.limit, 550000);
      expect(flexWithCarryover.remaining, 350000);

      // 3. Settled via carryover wallet transfer -> unsettled drops to 0, regular Flex stays 500.000
      final carryoverTransfer = WalletTransfer(
        id: 1,
        fromWalletId: 1,
        toWalletId: 2,
        amount: 50000,
        date: DateTime(2026, 11, 2),
        isCarryoverSettlement: true,
      );
      final transferredCarryover = BudgetCalculator.computeCarryover(
        walletId: 1,
        isMonthlyWallet: true,
        transactions: txs,
        walletTransfers: [carryoverTransfer],
        referenceDate: refDate,
        settlementAction: 'transfer',
      );
      expect(transferredCarryover.unsettledCarryover, 0);
      expect(transferredCarryover.shouldShowSettlementBanner, isFalse);

      final flexAfterSweep = BudgetCalculator.computeFlexBudget(
        walletId: 1,
        categories: const [gajiCat, makanCat, belanjaCat],
        budgetSummaries: summaries,
        transactions: txs,
        walletTransfers: [carryoverTransfer],
        selectedIncomeIds: const [],
        excludedTransferInIds: const [],
        carryover: transferredCarryover,
        referenceDate: refDate,
      );
      expect(flexAfterSweep.limit, 500000);
      expect(flexAfterSweep.regularTransferOutDeduction, 0);
    });

    test('deficit carryover automatically deducts from current month Flex Budget', () {
      final txs = [
        Transaction(
          id: 1,
          title: 'Gaji Okt',
          amount: 1000000,
          type: 'income',
          categoryId: 10,
          date: DateTime(2026, 10, 5),
          fundingSourceId: 1,
        ),
        Transaction(
          id: 2,
          title: 'Makan Okt (Over)',
          amount: 1050000,
          type: 'expense',
          categoryId: 1,
          date: DateTime(2026, 10, 20),
          fundingSourceId: 1,
        ),
        Transaction(
          id: 3,
          title: 'Gaji Nov',
          amount: 1500000,
          type: 'income',
          categoryId: 10,
          date: DateTime(2026, 11, 1),
          fundingSourceId: 1,
        ),
      ];

      final summaries = BudgetCalculator.computeEffectiveCategoryBudgets(
        categories: const [gajiCat, makanCat, belanjaCat],
        transactions: txs,
        budgetTransfers: const [],
        isMonthlyWallet: true,
        referenceDate: refDate,
      );

      final carryover = BudgetCalculator.computeCarryover(
        walletId: 1,
        isMonthlyWallet: true,
        transactions: txs,
        walletTransfers: const [],
        referenceDate: refDate,
      );

      expect(carryover.rawCarryover, -50000);
      expect(carryover.deficitCarryover, 50000);
      expect(carryover.shouldShowSettlementBanner, isFalse);

      final flex = BudgetCalculator.computeFlexBudget(
        walletId: 1,
        categories: const [gajiCat, makanCat, belanjaCat],
        budgetSummaries: summaries,
        transactions: txs,
        walletTransfers: const [],
        selectedIncomeIds: const [],
        excludedTransferInIds: const [],
        carryover: carryover,
        referenceDate: refDate,
      );

      // 1.500.000 - 1.000.000 (fixed) - 50.000 (deficit) = 450.000
      expect(flex.deficitCarryover, 50000);
      expect(flex.limit, 450000);
      expect(flex.remaining, 450000);
    });

    test('incoming wallet transfer defaults to Flex Budget, can be excluded, or allocated to a category without shrinking Flex', () {
      final txs = [
        Transaction(
          id: 1,
          title: 'Gaji Nov',
          amount: 2000000,
          type: 'income',
          categoryId: 10,
          date: DateTime(2026, 11, 1),
          fundingSourceId: 1,
        ),
      ];
      final transfers = [
        WalletTransfer(
          id: 99,
          fromWalletId: 1,
          toWalletId: 2,
          amount: 300000,
          date: DateTime(2026, 11, 10),
          isCarryoverSettlement: false,
        ),
        WalletTransfer(
          id: 100,
          fromWalletId: 2,
          toWalletId: 1,
          amount: 100000,
          date: DateTime(2026, 11, 12),
          toBudgetMode: 'flex',
        ),
        WalletTransfer(
          id: 101,
          fromWalletId: 2,
          toWalletId: 1,
          amount: 250000,
          date: DateTime(2026, 11, 14),
          toBudgetMode: 'category',
          toCategoryId: 1,
        ),
        WalletTransfer(
          id: 102,
          fromWalletId: 2,
          toWalletId: 1,
          amount: 500000,
          date: DateTime(2026, 11, 15),
          toBudgetMode: 'none',
        ),
      ];

      final summaries = BudgetCalculator.computeEffectiveCategoryBudgets(
        walletId: 1,
        categories: const [gajiCat, makanCat, belanjaCat],
        transactions: txs,
        budgetTransfers: const [],
        walletTransfers: transfers,
        isMonthlyWallet: true,
        referenceDate: refDate,
      );
      // Makan base 1.000.000 + 250.000 from wallet transfer = 1.250.000
      expect(summaries[1]!.effectiveBudget, 1250000);

      final carryover = BudgetCalculator.computeCarryover(
        walletId: 1,
        isMonthlyWallet: true,
        transactions: txs,
        walletTransfers: transfers,
        referenceDate: refDate,
      );
      expect(carryover.regularTransferOutThisMonth, 300000);

      // Default: transfer #100 (100k, 'flex') is included automatically,
      // #101 (250k, 'category') funds Makan's boost, #102 ('none') is ignored.
      final flexDefault = BudgetCalculator.computeFlexBudget(
        walletId: 1,
        categories: const [gajiCat, makanCat, belanjaCat],
        budgetSummaries: summaries,
        transactions: txs,
        walletTransfers: transfers,
        selectedIncomeIds: const [],
        excludedTransferInIds: const [],
        carryover: carryover,
        referenceDate: refDate,
      );

      // (2.000.000 + 100.000 + 250.000) - 1.250.000 (fixed) - 300.000 (out) = 800.000
      expect(flexDefault.limit, 800000);
      expect(flexDefault.regularTransferOutDeduction, 300000);

      // Opt-out #100 from Flex Budget
      final flexExcluded = BudgetCalculator.computeFlexBudget(
        walletId: 1,
        categories: const [gajiCat, makanCat, belanjaCat],
        budgetSummaries: summaries,
        transactions: txs,
        walletTransfers: transfers,
        selectedIncomeIds: const [],
        excludedTransferInIds: const ['100'],
        carryover: carryover,
        referenceDate: refDate,
      );
      expect(flexExcluded.limit, 700000);
    });

    test('transferring budget into a previously zero-budget category moves it from Flex to Fixed cleanly', () {
      final txs = [
        Transaction(
          id: 1,
          title: 'Gaji Nov',
          amount: 2000000,
          type: 'income',
          categoryId: 10,
          date: DateTime(2026, 11, 1),
          fundingSourceId: 1,
        ),
        Transaction(
          id: 2,
          title: 'Belanja Nov',
          amount: 50000,
          type: 'expense',
          categoryId: 2,
          date: DateTime(2026, 11, 10),
          fundingSourceId: 1,
        ),
      ];
      final catTransfers = [
        CategoryBudgetTransfer(
          id: 1,
          walletId: 1,
          fromCategoryId: 1,
          toCategoryId: 2,
          amount: 100000,
          date: DateTime(2026, 11, 8),
        ),
      ];

      final summaries = BudgetCalculator.computeEffectiveCategoryBudgets(
        categories: const [gajiCat, makanCat, belanjaCat],
        transactions: txs,
        budgetTransfers: catTransfers,
        isMonthlyWallet: true,
        referenceDate: refDate,
      );

      expect(summaries[1]!.effectiveBudget, 900000);
      expect(summaries[2]!.effectiveBudget, 100000);
      expect(summaries[2]!.remaining, 50000);

      final flex = BudgetCalculator.computeFlexBudget(
        walletId: 1,
        categories: const [gajiCat, makanCat, belanjaCat],
        budgetSummaries: summaries,
        transactions: txs,
        walletTransfers: const [],
        selectedIncomeIds: const [],
        excludedTransferInIds: const [],
        carryover: const CarryoverSummary(
          rawCarryover: 0,
          transferredOutAsCarryover: 0,
          unsettledCarryover: 0,
          regularTransferOutThisMonth: 0,
          isFlexCarryoverEnabled: false,
        ),
        referenceDate: refDate,
      );

      // Total fixed remains 900k + 100k = 1.000.000; Belanja expense is now covered by its new budget, not Flex!
      expect(flex.limit, 1000000);
      expect(flex.used, 0);
      expect(flex.remaining, 1000000);
    });
  });
}
