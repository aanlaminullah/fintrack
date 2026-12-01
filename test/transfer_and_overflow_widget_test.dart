import 'package:fintrack/domain/entities/category.dart';
import 'package:fintrack/domain/entities/category_budget_transfer.dart';
import 'package:fintrack/domain/entities/carryover_settlement.dart';
import 'package:fintrack/domain/entities/funding_source.dart';
import 'package:fintrack/domain/entities/transaction.dart';
import 'package:fintrack/domain/entities/wallet.dart';
import 'package:fintrack/domain/entities/wallet_transfer.dart';
import 'package:fintrack/presentation/pages/add_transaction_page.dart';
import 'package:fintrack/presentation/pages/category_budget_transfer_page.dart';
import 'package:fintrack/presentation/pages/wallet_transfer_page.dart';
import 'package:fintrack/presentation/providers/carryover_provider.dart';
import 'package:fintrack/presentation/providers/category_budget_transfer_provider.dart';
import 'package:fintrack/presentation/providers/category_provider.dart';
import 'package:fintrack/presentation/providers/flex_budget_provider.dart';
import 'package:fintrack/presentation/providers/funding_source_provider.dart';
import 'package:fintrack/presentation/providers/transaction_provider.dart';
import 'package:fintrack/presentation/providers/wallet_provider.dart';
import 'package:fintrack/presentation/providers/wallet_transfer_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

class _FakeWalletList extends WalletListNotifier {
  final List<Wallet> initial;
  _FakeWalletList(this.initial);
  @override
  Future<List<Wallet>> build() async => initial;
}

class _FakeSelectedWallet extends SelectedWalletNotifier {
  final Wallet initial;
  _FakeSelectedWallet(this.initial);
  @override
  Wallet? build() => initial;
}

class _FakeWalletTransferList extends WalletTransferListNotifier {
  final List<WalletTransfer> initial;
  _FakeWalletTransferList(this.initial);
  @override
  Future<List<WalletTransfer>> build() async => initial;
}

class _FakeCategoryList extends CategoryList {
  final List<Category> initial;
  _FakeCategoryList(this.initial);
  @override
  Future<List<Category>> build() async => initial;
}

class _FakeTransactionList extends TransactionList {
  final List<Transaction> initial;
  _FakeTransactionList(this.initial);
  @override
  Future<List<Transaction>> build() async => initial;
}

class _FakeCategoryBudgetTransferList
    extends CategoryBudgetTransferListNotifier {
  final List<CategoryBudgetTransfer> initial;
  _FakeCategoryBudgetTransferList(this.initial);
  @override
  Future<List<CategoryBudgetTransfer>> build() async => initial;
}

class _FakeFundingSourceList extends FundingSourceListNotifier {
  final List<FundingSource> initial;
  _FakeFundingSourceList(this.initial);
  @override
  Future<List<FundingSource>> build() async => initial;
}

class _FakeCarryoverSettlement extends CarryoverSettlementNotifier {
  @override
  Future<CarryoverSettlement?> build() async => null;
}

class _FakeFlexIncomeSettings extends FlexIncomeSettingsNotifier {
  @override
  List<String> build() => const [];
}

class _FakeFlexTransferInExclusion extends FlexTransferInExclusionNotifier {
  @override
  List<String> build() => const [];
}

List<dynamic> _buildBaseOverrides({
  required Wallet activeWallet,
  required List<Wallet> wallets,
  required List<Category> categories,
  required List<Transaction> transactions,
}) {
  return [
    walletListProvider.overrideWith(() => _FakeWalletList(wallets)),
    selectedWalletProvider.overrideWith(() => _FakeSelectedWallet(activeWallet)),
    walletTransferListProvider.overrideWith(
      () => _FakeWalletTransferList(const []),
    ),
    walletBalancesProvider.overrideWith(
      (ref) async => {for (final w in wallets) w.id!: 1000000},
    ),
    categoryListProvider.overrideWith(() => _FakeCategoryList(categories)),
    transactionListProvider.overrideWith(
      () => _FakeTransactionList(transactions),
    ),
    categoryBudgetTransferListProvider.overrideWith(
      () => _FakeCategoryBudgetTransferList(const []),
    ),
    fundingSourceListProvider.overrideWith(
      () => _FakeFundingSourceList(const [
        FundingSource(id: 1, name: 'Tunai', initialBalance: 5000000),
      ]),
    ),
    fundingSourceBalancesProvider.overrideWith((ref) async => {1: 5000000}),
    carryoverSettlementProvider.overrideWith(_FakeCarryoverSettlement.new),
    flexIncomeSettingsProvider.overrideWith(_FakeFlexIncomeSettings.new),
    flexExcludedTransferInProvider.overrideWith(
      _FakeFlexTransferInExclusion.new,
    ),
    expenseCategoriesByWalletProvider.overrideWith(
      (ref, walletId) async =>
          categories.where((c) => c.type == 'expense').toList(),
    ),
  ];
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  const walletDaily = Wallet(id: 1, name: 'Dompet Harian', isMonthly: true);
  const walletSavings = Wallet(id: 2, name: 'Tabungan', isMonthly: false);

  const catGaji = Category(
    id: 10,
    name: 'Gaji',
    icon: 'attach_money',
    color: 0xFF81C784,
    type: 'income',
  );
  const catMakanWeekly = Category(
    id: 1,
    name: 'Makan',
    icon: 'fastfood',
    color: 0xFFE57373,
    type: 'expense',
    budget: 200000,
    isWeekly: true,
  );
  const catBensin = Category(
    id: 2,
    name: 'Bensin',
    icon: 'directions_car',
    color: 0xFF64B5F6,
    type: 'expense',
    budget: 300000,
    isWeekly: false,
  );
  const catBelanjaFlex = Category(
    id: 3,
    name: 'Belanja',
    icon: 'shopping_cart',
    color: 0xFFFFD54F,
    type: 'expense',
    budget: 0,
    isWeekly: false,
  );

  testWidgets(
    'AddTransactionPage detects weekly category overflow and opens split dialog',
    (tester) async {
      final now = DateTime.now();
      // Monthly budget 200k -> weekly ~46k. Spent 30k this week -> ~16k left.
      final txs = [
        Transaction(
          id: 1,
          title: 'Gaji',
          amount: 1000000,
          type: 'income',
          categoryId: 10,
          date: DateTime(now.year, now.month, 1),
          fundingSourceId: 1,
        ),
        Transaction(
          id: 2,
          title: 'Makan Siang',
          amount: 30000,
          type: 'expense',
          categoryId: 1,
          date: now,
          fundingSourceId: 1,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: _buildBaseOverrides(
            activeWallet: walletDaily,
            wallets: const [walletDaily, walletSavings],
            categories: const [
              catGaji,
              catMakanWeekly,
              catBensin,
              catBelanjaFlex,
            ],
            transactions: txs,
          ).cast(),
          child: const MaterialApp(home: AddTransactionPage()),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Nominal field to show custom keypad, enter 30.000
      await tester.tap(find.widgetWithText(TextFormField, 'Nominal (Rp)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3'));
      await tester.tap(find.text('0'));
      await tester.tap(find.text('000'));
      await tester.pumpAndSettle();

      // Open category picker
      await tester.tap(find.text('Pilih Kategori (Tab)'));
      await tester.pumpAndSettle();

      // Weekly badge shows '/mg'
      expect(find.textContaining('/mg'), findsOneWidget);

      // Tap weekly Makan category -> should trigger overflow dialog!
      await tester.tap(find.text('Makan'));
      await tester.pumpAndSettle();

      expect(find.text('Pilih Tambahan Budget'), findsOneWidget);
      expect(find.textContaining('Budget Makan tidak cukup'), findsOneWidget);
    },
  );

  testWidgets(
    'AddTransactionPage detects Flex Budget overflow and warns on save if not split',
    (tester) async {
      final now = DateTime.now();
      // Income 530k, fixed budgets 200k + 300k = 500k -> Flex limit = 30k!
      final txs = [
        Transaction(
          id: 1,
          title: 'Gaji',
          amount: 530000,
          type: 'income',
          categoryId: 10,
          date: DateTime(now.year, now.month, 1),
          fundingSourceId: 1,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: _buildBaseOverrides(
            activeWallet: walletDaily,
            wallets: const [walletDaily, walletSavings],
            categories: const [
              catGaji,
              catMakanWeekly,
              catBensin,
              catBelanjaFlex,
            ],
            transactions: txs,
          ).cast(),
          child: const MaterialApp(home: AddTransactionPage()),
        ),
      );
      await tester.pumpAndSettle();

      // Enter title and nominal 50.000 (> Flex remaining 30.000)
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Judul Transaksi'),
        'Sepatu',
      );
      await tester.tap(find.widgetWithText(TextFormField, 'Nominal (Rp)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5'));
      await tester.tap(find.text('0'));
      await tester.tap(find.text('000'));
      await tester.pumpAndSettle();

      // Open category picker & tap Flex category 'Belanja'
      await tester.tap(find.text('Pilih Kategori (Tab)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Belanja'));
      await tester.pumpAndSettle();

      // Overflow dialog should appear specifically for Flex Budget
      expect(find.text('Pilih Tambahan Budget'), findsOneWidget);
      expect(
        find.textContaining('Flex Budget tidak cukup'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'WalletTransferPage validates empty/same wallet and renders active wallets',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: _buildBaseOverrides(
            activeWallet: walletDaily,
            wallets: const [walletDaily, walletSavings],
            categories: const [catGaji, catBensin],
            transactions: const [],
          ).cast(),
          child: const MaterialApp(home: WalletTransferPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Transfer Antar Wallet'), findsOneWidget);
      expect(find.text('Alokasi Anggaran di Wallet Tujuan'), findsOneWidget);
      expect(find.text('Flex Budget (Dana Bebas)'), findsOneWidget);
      expect(find.text('Sekaligus pindahkan Sumber Dana?'), findsOneWidget);
      expect(find.text('Kategori: Bensin'), findsNothing);

      // Submit without selecting destination wallet -> form validator catches it
      await tester.ensureVisible(find.text('Simpan Transfer Wallet'));
      await tester.tap(find.text('Simpan Transfer Wallet'));
      await tester.pumpAndSettle();

      expect(find.text('Pilih wallet tujuan'), findsOneWidget);
    },
  );

  testWidgets(
    'CategoryBudgetTransferPage renders live preview when categories and amount are chosen',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: _buildBaseOverrides(
            activeWallet: walletDaily,
            wallets: const [walletDaily],
            categories: const [catBensin, catBelanjaFlex],
            transactions: const [],
          ).cast(),
          child: const MaterialApp(
            home: CategoryBudgetTransferPage(
              initialFromCategory: catBensin,
              initialToCategory: catBelanjaFlex,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nominal Dipindahkan (Rp)'),
        '70000',
      );
      await tester.pumpAndSettle();

      expect(find.text('Pratinjau Perubahan Sisa Anggaran'), findsOneWidget);
    },
  );
}
