import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/entities/category.dart';
import '../../domain/entities/transaction.dart' as entity;
import '../../domain/entities/funding_source.dart';
import '../providers/category_provider.dart';
import '../providers/category_budget_transfer_provider.dart';
import '../providers/carryover_provider.dart';
import '../providers/transaction_provider.dart';
import '../providers/wallet_provider.dart'; // PERBAIKAN: Import ditambahkan
import '../providers/wallet_transfer_provider.dart';
import '../providers/funding_source_provider.dart';
import '../providers/flex_budget_provider.dart';
import '../../core/utils/app_icons.dart';
import '../../core/utils/budget_calculator.dart';
import '../../core/utils/currency_formatter.dart';

class AddTransactionPage extends ConsumerStatefulWidget {
  final entity.Transaction? transactionToEdit;

  const AddTransactionPage({super.key, this.transactionToEdit});

  @override
  ConsumerState<AddTransactionPage> createState() => _AddTransactionPageState();
}

class _AddTransactionPageState extends ConsumerState<AddTransactionPage> {
  final _formKey = GlobalKey<FormState>();

  Timer? _deleteTimer;
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  final FocusNode _titleFocusNode = FocusNode();

  String _type = 'expense';
  DateTime _selectedDate = DateTime.now();
  Category? _selectedCategory;
  Category? _overflowCategory;
  int? _splitMainAmount;
  int? _splitOverflowAmount;
  bool _useAutoBudgetTransfer = false;
  bool _isCategoryInitialized = false;
  bool _isAmountFocused = false;
  FundingSource? _selectedFundingSource;
  bool _isFundingSourceInitialized = false;

  @override
  void initState() {
    super.initState();
    if (widget.transactionToEdit != null) {
      final t = widget.transactionToEdit!;
      _titleController.text = t.title;

      final formatter = NumberFormat.currency(
        locale: 'id_ID',
        symbol: '',
        decimalDigits: 0,
      );
      _amountController.text = formatter.format(t.amount);

      _type = t.type;
      _selectedDate = t.date;
    }
  }

  @override
  void dispose() {
    _deleteTimer?.cancel();
    _titleController.dispose();
    _amountController.dispose();
    _titleFocusNode.dispose();
    super.dispose();
  }

  // --- LOGIC KEYBOARD CUSTOM ---
  void _onKeyTap(String value) {
    String currentText = _amountController.text.replaceAll(
      RegExp(r'[^0-9]'),
      '',
    );
    if (currentText == '0') currentText = '';
    String newText = currentText + value;
    _formatAndSetAmount(newText);
  }

  void _onBackspace() {
    String currentText = _amountController.text.replaceAll(
      RegExp(r'[^0-9]'),
      '',
    );
    if (currentText.isNotEmpty) {
      String newText = currentText.substring(0, currentText.length - 1);
      _formatAndSetAmount(newText);
    }
  }

  void _onTripleZero() {
    String currentText = _amountController.text.replaceAll(
      RegExp(r'[^0-9]'),
      '',
    );
    if (currentText.isNotEmpty) {
      String newText = currentText + "000";
      _formatAndSetAmount(newText);
    }
  }

  void _formatAndSetAmount(String rawString) {
    if (rawString.isEmpty) {
      _amountController.text = '';
      return;
    }
    int value = int.tryParse(rawString) ?? 0;
    final formatter = NumberFormat.currency(
      locale: 'id_ID',
      symbol: '',
      decimalDigits: 0,
    );
    _amountController.text = formatter.format(value);
  }

  void _submitData() async {
    if (_formKey.currentState!.validate()) {
      if (_selectedCategory == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pilih kategori terlebih dahulu!')),
        );
        return;
      }

      if (_selectedFundingSource == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pilih sumber dana terlebih dahulu!')),
        );
        return;
      }

      final title = _titleController.text;
      final amountStr = _amountController.text.replaceAll('.', '');
      final amount = int.tryParse(amountStr) ?? 0;

      if (amount <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nominal harus lebih dari 0')),
        );
        return;
      }

      // Jika ada split overflow aktif, simpan transaksi sesuai metode yang dipilih
      if (_overflowCategory != null &&
          _splitMainAmount != null &&
          _splitOverflowAmount != null) {
        await _saveSplitTransactions(
          title,
          _splitMainAmount!,
          _splitOverflowAmount!,
        );
        return;
      }

      // Cek ulang overflow jika user mengubah nominal setelah memilih kategori
      if (widget.transactionToEdit == null && _type == 'expense') {
        final ctx = _computeCurrentBudgetContext();
        final remaining = _remainingForCategory(
          _selectedCategory!,
          ctx.summaries,
          ctx.flexResult,
        );
        if (amount > remaining) {
          final isMainFlex =
              (ctx.summaries[_selectedCategory!.id]?.effectiveBudget ?? 0) <= 0;
          final expenseCats = (ref.read(categoryListProvider).value ?? [])
              .cast<Category>()
              .where((c) => c.type == 'expense' && c.id != null)
              .toList();
          final resolution = await _showOverflowCategoryDialog(
            pageContext: context,
            overflowAmount: amount - (remaining > 0 ? remaining : 0),
            mainCategory: _selectedCategory!,
            isMainFlex: isMainFlex,
            allExpenseCategories: expenseCats,
            summaries: ctx.summaries,
            flexBudgetRemaining: ctx.flexResult.remaining,
          );
          if (resolution != null) {
            final mainAmt = remaining > 0 ? remaining : 0;
            final overflowAmt = amount - mainAmt;
            setState(() {
              _overflowCategory = resolution.targetCategory;
              _splitMainAmount = mainAmt;
              _splitOverflowAmount = overflowAmt;
              _useAutoBudgetTransfer = resolution.useAutoTransfer;
            });
            await _saveSplitTransactions(title, mainAmt, overflowAmt);
            return;
          }
        }
      }

      if (_type == 'expense') {
        final shouldProceed = await _checkSafetyNet(amount);
        if (!shouldProceed) return;
      }

      _saveToDatabase(title, amount);
    }
  }

  ({
    Map<int, CategoryBudgetSummary> summaries,
    FlexBudgetResult flexResult,
  }) _computeCurrentBudgetContext() {
    final currentWallet = ref.read(selectedWalletProvider);
    final categories = (ref.read(categoryListProvider).value ?? [])
        .cast<Category>()
        .toList();
    final transactions = ref.read(transactionListProvider).value ?? [];
    final budgetTransfers =
        ref.read(categoryBudgetTransferListProvider).value ?? [];
    final walletTransfers = ref.read(walletTransferListProvider).value ?? [];
    final selectedIncomeIds = ref.read(flexIncomeSettingsProvider);
    final excludedTransferInIds = ref.read(flexExcludedTransferInProvider);
    final carryover = ref.read(walletCarryoverProvider);
    final now = DateTime.now();
    final excludeId = widget.transactionToEdit?.id;

    final summaries = BudgetCalculator.computeEffectiveCategoryBudgets(
      walletId: currentWallet?.id,
      categories: categories,
      transactions: transactions,
      budgetTransfers: budgetTransfers,
      walletTransfers: walletTransfers,
      isMonthlyWallet: currentWallet?.isMonthly ?? true,
      referenceDate: now,
      excludeTransactionId: excludeId,
    );

    final flexResult = BudgetCalculator.computeFlexBudget(
      walletId: currentWallet?.id ?? 0,
      categories: categories,
      budgetSummaries: summaries,
      transactions: transactions,
      walletTransfers: walletTransfers,
      selectedIncomeIds: selectedIncomeIds,
      excludedTransferInIds: excludedTransferInIds,
      carryover: carryover,
      referenceDate: now,
      excludeTransactionId: excludeId,
    );

    return (summaries: summaries, flexResult: flexResult);
  }

  int _remainingForCategory(
    Category category,
    Map<int, CategoryBudgetSummary> summaries,
    FlexBudgetResult flexResult,
  ) {
    final summary = category.id != null ? summaries[category.id!] : null;
    if (summary != null && summary.effectiveBudget > 0) {
      return summary.remaining;
    }
    return flexResult.remaining;
  }

  Future<bool> _checkSafetyNet(int newAmount) async {
    final transactionState = ref.read(transactionListProvider);
    final currentWallet = ref.read(selectedWalletProvider);

    if (!transactionState.hasValue) return true;

    final allTransactions = transactionState.value!;
    final walletTransfers = ref.read(walletTransferListProvider).value ?? [];
    final excludeId = widget.transactionToEdit?.id;

    // 1. CEK SALDO WALLET GLOBAL (termasuk transfer antar wallet)
    final filteredTx = excludeId == null
        ? allTransactions
        : allTransactions.where((t) => t.id != excludeId).toList();
    final currentBalance = currentWallet?.id != null
        ? BudgetCalculator.computeSingleWalletBalance(
            walletId: currentWallet!.id!,
            transactions: filteredTx,
            transfers: walletTransfers,
          )
        : 0;
    final balanceAfterTransaction = currentBalance - newAmount;

    // 2. CEK KATEGORI (Mingguan, Bulanan/Efektif, atau Flex Budget)
    bool isOverCategory = false;
    String categoryWarning = '';

    final ctx = _computeCurrentBudgetContext();
    final catSummary = _selectedCategory?.id != null
        ? ctx.summaries[_selectedCategory!.id!]
        : null;

    if (catSummary != null && catSummary.effectiveBudget > 0) {
      final remaining = catSummary.remaining;
      if (newAmount > remaining) {
        isOverCategory = true;
        final label = catSummary.isWeeklyActive
            ? 'Budget Mingguan ${_selectedCategory!.name}'
            : 'Budget ${_selectedCategory!.name}';
        categoryWarning =
            '$label akan jebol (Over)! Sisa: ${_formatRupiah(remaining)}';
      }
    } else {
      final flexRemaining = ctx.flexResult.remaining;
      if (newAmount > flexRemaining) {
        isOverCategory = true;
        categoryWarning =
            'Flex Budget akan jebol (Over Limit)! Sisa Flex: ${_formatRupiah(flexRemaining)}';
      }
    }

    // 3. CEK SALDO SUMBER DANA (Tunai/Rekening)
    bool isFundingSourceInsufficient = false;
    int fundingSourceBalance = 0;
    if (_type == 'expense' && _selectedFundingSource != null) {
      final balances = await ref.read(fundingSourceBalancesProvider.future);
      fundingSourceBalance = balances[_selectedFundingSource!.id] ?? 0;
      if (newAmount > fundingSourceBalance) {
        isFundingSourceInsufficient = true;
      }
    }

    if (balanceAfterTransaction < 0 ||
        isOverCategory ||
        isFundingSourceInsufficient) {
      return await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: Colors.orange),
                  SizedBox(width: 8),
                  Text('Peringatan Keuangan'),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (balanceAfterTransaction < 0) ...[
                    const Text(
                      'âš ï¸ SISA SALDO TIDAK CUKUP!',
                      style: TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('Saldo tersedia: ${_formatRupiah(currentBalance)}'),
                    Text(
                      'Setelah transaksi: ${_formatRupiah(balanceAfterTransaction)} (MINUS)',
                    ),
                    const Divider(),
                  ],
                  if (isOverCategory) ...[
                    Text(
                      'âš ï¸ $categoryWarning',
                      style: TextStyle(
                        color: Colors.orange[800],
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (isFundingSourceInsufficient) ...[
                    Text(
                      'âš ï¸ Saldo ${_selectedFundingSource!.name} tidak cukup!',
                      style: TextStyle(
                        color: Colors.orange[800],
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Saldo ${_selectedFundingSource!.name}: ${_formatRupiah(fundingSourceBalance)}',
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 10),
                  const Text('Apakah Anda yakin tetap ingin menyimpan?'),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                  child: const Text(
                    'Tetap Simpan',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ) ??
          false;
    }

    return true;
  }

  void _saveToDatabase(String title, int amount) async {
    try {
      if (widget.transactionToEdit == null) {
        final newTransaction = entity.Transaction(
          title: title,
          amount: amount,
          type: _type,
          categoryId: _selectedCategory!.id!,
          date: _selectedDate,
          fundingSourceId: _selectedFundingSource!.id!,
        );
        await ref
            .read(transactionListProvider.notifier)
            .addTransaction(newTransaction);
      } else {
        final updatedTransaction = entity.Transaction(
          id: widget.transactionToEdit!.id,
          title: title,
          amount: amount,
          type: _type,
          categoryId: _selectedCategory!.id!,
          date: _selectedDate,
          fundingSourceId: _selectedFundingSource!.id!,
        );
        await ref
            .read(transactionListProvider.notifier)
            .updateTransaction(updatedTransaction);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _saveSplitTransactions(
    String title,
    int mainAmount,
    int overflowAmount,
  ) async {
    try {
      if (_useAutoBudgetTransfer && overflowAmount > 0) {
        final fullTx = entity.Transaction(
          title: title,
          amount: mainAmount + overflowAmount,
          type: 'expense',
          categoryId: _selectedCategory!.id!,
          date: _selectedDate,
          fundingSourceId: _selectedFundingSource!.id!,
        );
        await ref.read(transactionListProvider.notifier).addTransaction(fullTx);
        await ref
            .read(categoryBudgetTransferListProvider.notifier)
            .addTransfer(
              fromCategoryId: _overflowCategory!.id!,
              toCategoryId: _selectedCategory!.id!,
              amount: overflowAmount,
              date: _selectedDate,
              note: 'Auto-transfer saat transaksi: $title',
            );
      } else {
        if (mainAmount > 0) {
          final t1 = entity.Transaction(
            title: title,
            amount: mainAmount,
            type: 'expense',
            categoryId: _selectedCategory!.id!,
            date: _selectedDate,
            fundingSourceId: _selectedFundingSource!.id!,
          );
          await ref.read(transactionListProvider.notifier).addTransaction(t1);
        }

        if (overflowAmount > 0) {
          final t2 = entity.Transaction(
            title: title,
            amount: overflowAmount,
            type: 'expense',
            categoryId: _overflowCategory!.id!,
            date: _selectedDate,
            fundingSourceId: _selectedFundingSource!.id!,
          );
          await ref.read(transactionListProvider.notifier).addTransaction(t2);
        }
      }

      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<({Category targetCategory, bool useAutoTransfer})?>
      _showOverflowCategoryDialog({
    required BuildContext pageContext,
    required int overflowAmount,
    required Category mainCategory,
    required bool isMainFlex,
    required List<Category> allExpenseCategories,
    required Map<int, CategoryBudgetSummary> summaries,
    required int flexBudgetRemaining,
  }) {
    final mainSummary =
        mainCategory.id != null ? summaries[mainCategory.id!] : null;
    final canMainAutoTransfer =
        !isMainFlex && !(mainSummary?.isWeeklyActive ?? false);

    // Jika kategori utama adalah Flex, hanya tawarkan kategori ber-budget yang masih punya sisa.
    final candidateCategories = allExpenseCategories.where((cat) {
      if (cat.id == mainCategory.id) return false;
      final summary = cat.id != null ? summaries[cat.id!] : null;
      final isCatBudgeted = (summary?.effectiveBudget ?? 0) > 0;
      if (isMainFlex) {
        return isCatBudgeted && (summary?.remaining ?? 0) > 0;
      }
      return true;
    }).toList();

    bool useAutoTransfer = false;

    return showDialog<({Category targetCategory, bool useAutoTransfer})>(
      context: pageContext,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Pilih Tambahan Budget',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isMainFlex
                        ? 'Flex Budget tidak cukup.\nAmbil ${_formatRupiah(overflowAmount)} dari kategori ber-budget:'
                        : 'Budget ${mainCategory.name} tidak cukup.\nAlokasikan ${_formatRupiah(overflowAmount)} dari kategori:',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[700],
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                  if (canMainAutoTransfer) ...[
                    const SizedBox(height: 10),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: false,
                          label: Text(
                            'Pecah Transaksi',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Text(
                            'Transfer Budget',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                      selected: {useAutoTransfer},
                      onSelectionChanged: (sel) {
                        setDialogState(() => useAutoTransfer = sel.first);
                      },
                    ),
                  ],
                ],
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              content: SizedBox(
                width: double.maxFinite,
                child: candidateCategories.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Tidak ada kategori ber-budget dengan sisa yang tersedia.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: candidateCategories.length,
                        itemBuilder: (_, index) {
                          final cat = candidateCategories[index];
                          final summary =
                              cat.id != null ? summaries[cat.id!] : null;
                          final hasBudget =
                              (summary?.effectiveBudget ?? 0) > 0;
                          final remaining =
                              hasBudget ? summary!.remaining : null;
                          final canTransferFromCat =
                              useAutoTransfer &&
                              hasBudget &&
                              !(summary?.isWeeklyActive ?? false);
                          final disabledForMode =
                              useAutoTransfer && !canTransferFromCat;

                          return ListTile(
                            enabled: !disabledForMode,
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Color(cat.color).withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                AppIcons.getIcon(cat.icon),
                                color: Color(cat.color),
                                size: 20,
                              ),
                            ),
                            title: Text(cat.name),
                            subtitle: disabledForMode
                                ? const Text(
                                    'Hanya untuk kategori bulanan ber-budget',
                                    style: TextStyle(fontSize: 10),
                                  )
                                : null,
                            trailing: remaining != null
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (remaining >= 0
                                              ? Colors.green
                                              : Colors.red)
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      summary!.isWeeklyActive
                                          ? '${_compactNumber(remaining)}/mg'
                                          : _compactNumber(remaining),
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: remaining >= 0
                                            ? Colors.green[700]
                                            : Colors.red[700],
                                      ),
                                    ),
                                  )
                                : Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (flexBudgetRemaining >= 0
                                              ? Colors.teal
                                              : Colors.orange)
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'Flex ${_compactNumber(flexBudgetRemaining)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: flexBudgetRemaining >= 0
                                            ? Colors.teal
                                            : Colors.orange[700],
                                      ),
                                    ),
                                  ),
                            onTap: disabledForMode
                                ? null
                                : () => Navigator.pop(ctx, (
                                    targetCategory: cat,
                                    useAutoTransfer: useAutoTransfer,
                                  )),
                          );
                        },
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Batal'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _formatRupiah(int amount) {
    return NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    ).format(amount);
  }

  String _compactNumber(int value) => formatCompactNumber(value);

  void _showCategoryPicker() {
    setState(() => _isAmountFocused = false);
    FocusManager.instance.primaryFocus?.unfocus();
    final pageContext = context;

    showModalBottomSheet(
      context: pageContext,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return Consumer(
              builder: (context, ref, child) {
                final categoryListState = ref.watch(categoryListProvider);
                final transactionsAsync = ref.watch(transactionListProvider);
                final budgetTransfers =
                    ref.watch(categoryBudgetTransferListProvider).value ?? [];
                final walletTransfers =
                    ref.watch(walletTransferListProvider).value ?? [];
                final selectedIncomeIds = ref.watch(flexIncomeSettingsProvider);
                final excludedTransferInIds =
                    ref.watch(flexExcludedTransferInProvider);
                final carryover = ref.watch(walletCarryoverProvider);
                final currentWallet = ref.watch(selectedWalletProvider);
                final isMonthly = currentWallet?.isMonthly ?? true;
                final now = DateTime.now();
                final excludeId = widget.transactionToEdit?.id;

                final allCategories = (categoryListState.value ?? [])
                    .cast<Category>()
                    .toList();
                final transactions = transactionsAsync.value ?? [];

                final summaries =
                    BudgetCalculator.computeEffectiveCategoryBudgets(
                      walletId: currentWallet?.id,
                      categories: allCategories,
                      transactions: transactions,
                      budgetTransfers: budgetTransfers,
                      walletTransfers: walletTransfers,
                      isMonthlyWallet: isMonthly,
                      referenceDate: now,
                      excludeTransactionId: excludeId,
                    );

                final flexBudget = BudgetCalculator.computeFlexBudget(
                  walletId: currentWallet?.id ?? 0,
                  categories: allCategories,
                  budgetSummaries: summaries,
                  transactions: transactions,
                  walletTransfers: walletTransfers,
                  selectedIncomeIds: selectedIncomeIds,
                  excludedTransferInIds: excludedTransferInIds,
                  carryover: carryover,
                  referenceDate: now,
                  excludeTransactionId: excludeId,
                );

                final formatter = NumberFormat.currency(
                  locale: 'id_ID',
                  symbol: 'Rp ',
                  decimalDigits: 0,
                );

                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 50,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Pilih Kategori',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          // Tampilkan sisa flex budget hanya untuk pengeluaran
                          if (_type == 'expense')
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text(
                                  'Sisa Flex Budget',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey,
                                  ),
                                ),
                                Text(
                                  formatter.format(flexBudget.remaining),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: flexBudget.remaining >= 0
                                        ? Colors.teal
                                        : Colors.red,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: categoryListState.when(
                        data: (categories) {
                          final filtered = categories
                              .where((c) => c.type == _type)
                              .toList();
                          return GridView.builder(
                            controller: scrollController,
                            padding: const EdgeInsets.all(16),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 4,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 16,
                                  childAspectRatio: 0.72,
                                ),
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final cat = filtered[index];
                              final isSelected =
                                  _selectedCategory?.id == cat.id;

                              // Hitung sisa budget kategori ini (mingguan, bulanan/efektif, atau Flex)
                              final summary =
                                  cat.id != null ? summaries[cat.id!] : null;
                              final hasBudget =
                                  (summary?.effectiveBudget ?? 0) > 0;
                              String? remainingLabel;
                              Color? remainingColor;
                              if (_type == 'expense' && hasBudget) {
                                final remaining = summary!.remaining;
                                remainingColor = remaining >= 0
                                    ? Colors.green[700]
                                    : Colors.red[700];
                                remainingLabel = summary.isWeeklyActive
                                    ? '${_compactNumber(remaining)}/mg'
                                    : _compactNumber(remaining);
                              }

                              return GestureDetector(
                                onTap: () async {
                                  final amountStr = _amountController.text
                                      .replaceAll('.', '');
                                  final amount = int.tryParse(amountStr) ?? 0;
                                  final remaining = _remainingForCategory(
                                    cat,
                                    summaries,
                                    flexBudget,
                                  );

                                  if (widget.transactionToEdit == null &&
                                      amount > 0 &&
                                      _type == 'expense' &&
                                      amount > remaining) {
                                    final mainAmt =
                                        remaining > 0 ? remaining : 0;
                                    final overflow = amount - mainAmt;
                                    final resolution =
                                        await _showOverflowCategoryDialog(
                                          pageContext: pageContext,
                                          overflowAmount: overflow,
                                          mainCategory: cat,
                                          isMainFlex: !hasBudget,
                                          allExpenseCategories: filtered,
                                          summaries: summaries,
                                          flexBudgetRemaining:
                                              flexBudget.remaining,
                                        );
                                    if (resolution != null) {
                                      setState(() {
                                        _selectedCategory = cat;
                                        _overflowCategory =
                                            resolution.targetCategory;
                                        _splitMainAmount = mainAmt;
                                        _splitOverflowAmount = overflow;
                                        _useAutoBudgetTransfer =
                                            resolution.useAutoTransfer;
                                        _isCategoryInitialized = true;
                                      });
                                      if (context.mounted) {
                                        Navigator.pop(context);
                                      }
                                    }
                                    return;
                                  }
                                  // Seleksi normal (tanpa split)
                                  setState(() {
                                    _selectedCategory = cat;
                                    _overflowCategory = null;
                                    _splitMainAmount = null;
                                    _splitOverflowAmount = null;
                                    _useAutoBudgetTransfer = false;
                                    _isCategoryInitialized = true;
                                  });
                                  Navigator.pop(context);
                                },
                                child: Column(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Color(
                                          cat.color,
                                        ).withOpacity(isSelected ? 0.4 : 0.1),
                                        shape: BoxShape.circle,
                                        border: isSelected
                                            ? Border.all(
                                                color: Color(cat.color),
                                                width: 2,
                                              )
                                            : null,
                                      ),
                                      child: Icon(
                                        AppIcons.getIcon(cat.icon),
                                        color: Color(cat.color),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      cat.name,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (remainingLabel != null) ...[
                                      const SizedBox(height: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: remainingColor?.withOpacity(
                                            0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          remainingLabel,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: remainingColor,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          );
                        },
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (err, _) => Center(child: Text('$err')),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  void _presentDatePicker() {
    setState(() => _isAmountFocused = false);
    FocusManager.instance.primaryFocus?.unfocus();
    showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    ).then((pickedDate) {
      if (pickedDate == null) return;
      setState(() {
        _selectedDate = pickedDate;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final categoryListState = ref.watch(categoryListProvider);
    final fundingSourceListState = ref.watch(fundingSourceListProvider);
    final isEditMode = widget.transactionToEdit != null;

    categoryListState.whenData((categories) {
      final filteredCategories = categories
          .where((c) => c.type == _type)
          .toList();
      if (isEditMode && !_isCategoryInitialized && _selectedCategory == null) {
        try {
          final oldCategory = filteredCategories.firstWhere(
            (c) => c.id == widget.transactionToEdit!.categoryId,
          );
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted)
              setState(() {
                _selectedCategory = oldCategory;
                _isCategoryInitialized = true;
              });
          });
        } catch (_) {}
      }
    });

    fundingSourceListState.whenData((fundingSources) {
      final activeSources = fundingSources.where((fs) => fs.isActive).toList();
      if (isEditMode &&
          !_isFundingSourceInitialized &&
          _selectedFundingSource == null) {
        try {
          final oldFundingSource = fundingSources.firstWhere(
            (fs) => fs.id == widget.transactionToEdit!.fundingSourceId,
          );
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() {
                _selectedFundingSource = oldFundingSource;
                _isFundingSourceInitialized = true;
              });
            }
          });
        } catch (_) {
          if (activeSources.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() {
                  _selectedFundingSource = activeSources.first;
                  _isFundingSourceInitialized = true;
                });
              }
            });
          }
        }
      } else if (!isEditMode &&
          _selectedFundingSource == null &&
          activeSources.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _selectedFundingSource == null) {
            setState(() {
              _selectedFundingSource = activeSources.first;
            });
          }
        });
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(isEditMode ? 'Edit Transaksi' : 'Tambah Transaksi'),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'expense',
                            label: Text('Pengeluaran'),
                            icon: Icon(Icons.arrow_upward),
                          ),
                          ButtonSegment(
                            value: 'income',
                            label: Text('Pemasukan'),
                            icon: Icon(Icons.arrow_downward),
                          ),
                        ],
                        selected: {_type},
                        onSelectionChanged: (newSelection) {
                          setState(() {
                            _type = newSelection.first;
                            _selectedCategory = null;
                            _overflowCategory = null;
                            _splitMainAmount = null;
                            _splitOverflowAmount = null;
                            _useAutoBudgetTransfer = false;
                            _isCategoryInitialized = false;
                          });
                        },
                        style: ButtonStyle(
                          backgroundColor:
                              WidgetStateProperty.resolveWith<Color>((states) {
                                if (states.contains(WidgetState.selected))
                                  return _type == 'expense'
                                      ? Colors.red.shade100
                                      : Colors.green.shade100;
                                return Colors.transparent;
                              }),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _titleController,
                      focusNode: _titleFocusNode,
                      autofocus: true,
                      textInputAction: TextInputAction.next,
                      onFieldSubmitted: (_) {
                        _titleFocusNode.unfocus();
                        setState(() {
                          _isAmountFocused = true;
                        });
                      },
                      textCapitalization: TextCapitalization.words,
                      inputFormatters: [CapitalizeWordsInputFormatter()],
                      onTap: () {
                        setState(() => _isAmountFocused = false);
                      },
                      decoration: InputDecoration(
                        labelText: 'Judul Transaksi',
                        hintText: 'Cth: Makan Siang',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        prefixIcon: const Icon(Icons.title),
                      ),
                      validator: (value) => (value == null || value.isEmpty)
                          ? 'Judul wajib diisi'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _amountController,
                      readOnly: true,
                      showCursor: true,
                      onTap: () {
                        _titleFocusNode.unfocus();
                        setState(() => _isAmountFocused = true);
                      },
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Nominal (Rp)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        enabledBorder: _isAmountFocused
                            ? OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: Colors.teal,
                                  width: 2,
                                ),
                              )
                            : null,
                        prefixIcon: const Icon(Icons.attach_money),
                      ),
                      validator: (value) => (value == null || value.isEmpty)
                          ? 'Nominal wajib diisi'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    InkWell(
                      onTap: _showCategoryPicker,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.category, color: Colors.grey),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _overflowCategory != null
                                        ? (_useAutoBudgetTransfer
                                            ? '${_selectedCategory!.name}  (Transfer dari ${_overflowCategory!.name})'
                                            : '${_selectedCategory!.name}  +  ${_overflowCategory!.name}')
                                        : (_selectedCategory?.name ??
                                              'Pilih Kategori'),
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: _selectedCategory == null
                                          ? Colors.grey[700]
                                          : Colors.black,
                                    ),
                                  ),
                                  if (_overflowCategory != null &&
                                      _splitMainAmount != null &&
                                      _splitOverflowAmount != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      _useAutoBudgetTransfer
                                          ? 'Utuh ${_formatRupiah(_splitMainAmount! + _splitOverflowAmount!)} (transfer budget ${_formatRupiah(_splitOverflowAmount!)})'
                                          : '${_formatRupiah(_splitMainAmount!)}  &  ${_formatRupiah(_splitOverflowAmount!)}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey[600],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (_selectedCategory != null) ...[
                              if (_overflowCategory != null) ...[
                                Icon(
                                  AppIcons.getIcon(_selectedCategory!.icon),
                                  color: Color(_selectedCategory!.color),
                                  size: 20,
                                ),
                                const SizedBox(width: 2),
                                const Icon(
                                  Icons.add,
                                  size: 14,
                                  color: Colors.grey,
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  AppIcons.getIcon(_overflowCategory!.icon),
                                  color: Color(_overflowCategory!.color),
                                  size: 20,
                                ),
                              ] else
                                Icon(
                                  AppIcons.getIcon(_selectedCategory!.icon),
                                  color: Color(_selectedCategory!.color),
                                ),
                            ],
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<FundingSource>(
                      value: _selectedFundingSource,
                      decoration: InputDecoration(
                        labelText: 'Sumber Dana',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        prefixIcon: const Icon(Icons.account_balance_wallet),
                      ),
                      items: (fundingSourceListState.value ?? [])
                          .where((fs) => fs.isActive)
                          .map(
                            (fs) => DropdownMenuItem(
                              value: fs,
                              child: Text(fs.name),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        setState(() {
                          _selectedFundingSource = value;
                        });
                      },
                      validator: (value) =>
                          value == null ? 'Pilih sumber dana' : null,
                    ),
                    const SizedBox(height: 16),
                    InkWell(
                      onTap: _presentDatePicker,
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'Tanggal',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon: const Icon(Icons.calendar_today),
                        ),
                        child: Text(
                          DateFormat(
                            'dd MMMM yyyy',
                            'id_ID',
                          ).format(_selectedDate),
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _submitData,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          isEditMode ? 'Simpan Perubahan' : 'Simpan Transaksi',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_isAmountFocused)
            Container(
              color: Colors.grey[100],
              padding: EdgeInsets.only(
                top: 10,
                bottom: 20 + MediaQuery.of(context).viewPadding.bottom,
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      _buildNumKey('1'),
                      _buildNumKey('2'),
                      _buildNumKey('3'),
                    ],
                  ),
                  Row(
                    children: [
                      _buildNumKey('4'),
                      _buildNumKey('5'),
                      _buildNumKey('6'),
                    ],
                  ),
                  Row(
                    children: [
                      _buildNumKey('7'),
                      _buildNumKey('8'),
                      _buildNumKey('9'),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: _onTripleZero,
                          child: _buildKeyContainer('000'),
                        ),
                      ),
                      _buildNumKey('0'),
                      Expanded(
                        child: GestureDetector(
                          onTap: _onBackspace,
                          onLongPressStart: (_) {
                            _deleteTimer = Timer.periodic(
                              const Duration(milliseconds: 100),
                              (timer) => _onBackspace(),
                            );
                          },
                          onLongPressEnd: (_) => _deleteTimer?.cancel(),
                          child: Container(
                            height: 60,
                            margin: const EdgeInsets.all(4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.red[50],
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: const [
                                BoxShadow(color: Colors.black12, blurRadius: 1),
                              ],
                            ),
                            child: const Icon(
                              Icons.backspace,
                              color: Colors.red,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.all(4.0),
                    child: SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: _showCategoryPicker,
                        icon: const Icon(Icons.category_outlined),
                        label: const Text('Pilih Kategori (Tab)'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal[700],
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildKeyContainer(String text) {
    return Container(
      height: 60,
      margin: const EdgeInsets.all(4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 1)],
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildNumKey(String value) {
    return Expanded(
      child: InkWell(
        onTap: () => _onKeyTap(value),
        child: Container(
          height: 60,
          margin: const EdgeInsets.all(4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 1)],
          ),
          child: Text(
            value,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
        ),
      ),
    );
  }
}

class CapitalizeWordsInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    String newText = newValue.text
        .split(' ')
        .map((word) {
          if (word.isNotEmpty) return word[0].toUpperCase() + word.substring(1);
          return '';
        })
        .join(' ');
    return TextEditingValue(text: newText, selection: newValue.selection);
  }
}
