import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/entities/category.dart';
import '../../domain/entities/transaction.dart';
import '../../domain/entities/wallet.dart'; // Import Wallet
import '../../core/utils/app_icons.dart';
import '../../core/utils/budget_calculator.dart';
import '../providers/category_budget_transfer_provider.dart';
import '../providers/category_provider.dart';
import '../providers/usecase_providers.dart';
import '../providers/flex_budget_provider.dart'; // Provider Flex
import '../providers/wallet_provider.dart'; // Provider Wallet
import '../widgets/carryover_settlement_banner.dart';
import 'category_budget_transfer_page.dart';
import 'flex_budget_detail_page.dart'; // Halaman Detail Flex
import 'category_budget_detail_page.dart'; // <--- Tambahkan import ini

class BudgetDetailPage extends ConsumerStatefulWidget {
  final List<Transaction> transactions;
  final List<Category> categories;

  const BudgetDetailPage({
    super.key,
    required this.transactions,
    required this.categories,
  });

  @override
  ConsumerState<BudgetDetailPage> createState() => _BudgetDetailPageState();
}

class _BudgetDetailPageState extends ConsumerState<BudgetDetailPage> {
  @override
  Widget build(BuildContext context) {
    final categoryListState = ref.watch(categoryListProvider);
    final effectiveSummaries = ref.watch(effectiveCategoryBudgetsProvider);
    final flexState = ref.watch(flexBudgetCalculationProvider);
    final currentWallet = ref.watch(selectedWalletProvider);

    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: const Text('Detail Anggaran'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Pindah Anggaran Kategori',
            icon: const Icon(Icons.swap_horiz),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const CategoryBudgetTransferPage(),
                ),
              );
            },
          ),
        ],
      ),
      body: categoryListState.when(
        data: (latestCategories) {
          // Filter kategori yang punya effective budget > 0
          var budgetedSummaries = latestCategories
              .cast<Category>()
              .where((c) => c.id != null)
              .map((c) => effectiveSummaries[c.id!])
              .whereType<CategoryBudgetSummary>()
              .where((s) => s.effectiveBudget > 0)
              .toList();

          // Sorting ID Ascending
          budgetedSummaries.sort(
            (a, b) => (a.category.id ?? 0).compareTo(b.category.id ?? 0),
          );

          if (currentWallet == null) return const SizedBox.shrink();

          // Total Item = Banner Carryover (1) + Flex Card (1) + Kategori Fixed (n)
          final totalItems = budgetedSummaries.length + 2;

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: totalItems,
            itemBuilder: (context, index) {
              if (index == 0) {
                return const CarryoverSettlementBanner();
              }

              // --- ITEM 1: FLEX BUDGET CARD ---
              if (index == 1) {
                return _buildFlexBudgetCard(context, flexState);
              }

              // --- ITEM LAIN: KATEGORI FIXED ---
              final summary = budgetedSummaries[index - 2];
              return _buildBudgetCard(summary, currentWallet);
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error: $err')),
      ),
    );
  }

  // --- WIDGET FLEX BUDGET ---
  Widget _buildFlexBudgetCard(BuildContext context, FlexBudgetState state) {
    Color statusColor = Colors.teal;
    if (state.percentage >= 1.0) {
      statusColor = Colors.red;
    } else if (state.percentage >= 0.75) {
      statusColor = Colors.orange;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.indigo.withOpacity(0.5), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.indigo.withOpacity(0.1),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FlexBudgetDetailPage()),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.indigo.withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: Colors.indigo,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "Flex Budget",
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: Colors.indigo,
                            ),
                          ),
                          Text(
                            'Batas Dinamis: ${_formatRupiah(state.limit)}',
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
                const SizedBox(height: 12),
                Stack(
                  alignment: Alignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: state.percentage,
                        backgroundColor: Colors.grey[200],
                        color: statusColor,
                        minHeight: 20,
                      ),
                    ),
                    Text(
                      '${(state.percentage * 100).toInt()}%',
                      style: TextStyle(
                        color: state.percentage > 0.5
                            ? Colors.white
                            : Colors.black87,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${_formatNumber(state.used)} / ${_formatNumber(state.limit)}',
                      style: TextStyle(
                        color: Colors.grey[800],
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      state.remaining < 0
                          ? 'Over: ${_formatNumber(state.remaining.abs())}'
                          : 'Sisa: ${_formatNumber(state.remaining)}',
                      style: TextStyle(
                        color: state.remaining < 0
                            ? Colors.red
                            : Colors.grey[600],
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- WIDGET BUDGET REGULER (FIXED) ---
  Widget _buildBudgetCard(
    CategoryBudgetSummary summary,
    Wallet wallet,
  ) {
    final category = summary.category;
    final int limit = summary.activePeriodLimit;
    final int expense = summary.spent;
    final int netTransfer = summary.transferIn - summary.transferOut;

    final double percentage = limit == 0 ? 0 : expense / limit;
    final int remaining = limit - expense;
    final double progressValue = percentage > 1.0 ? 1.0 : percentage;

    Color statusColor;
    String statusText;

    if (expense > limit) {
      statusColor = Colors.red;
      statusText = "Over";
    } else if (expense == limit && limit > 0) {
      statusColor = Colors.red;
      statusText = "Full";
    } else if (percentage >= 0.75) {
      statusColor = Colors.orange;
      statusText = "Waspada";
    } else {
      statusColor = Colors.green;
      statusText = "Aman";
    }

    final Color percentTextColor = percentage > 0.5
        ? Colors.white
        : Colors.black87;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      // Padding dipindah ke dalam InkWell di bawah agar efek klik full
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withOpacity(0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.05),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            // --- NAVIGASI KE HALAMAN DETAIL PER KATEGORI ---
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => CategoryBudgetDetailPage(category: category),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(16), // Padding dipindah ke sini
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Color(category.color).withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        AppIcons.getIcon(category.icon),
                        color: Color(category.color),
                      ),
                    ),
                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            category.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          if (netTransfer != 0)
                            Text(
                              'Penyesuaian transfer: ${netTransfer > 0 ? '+' : '-'}${_formatRupiah(netTransfer.abs())}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: netTransfer > 0
                                    ? Colors.teal
                                    : Colors.orange[800],
                              ),
                            ),
                        ],
                      ),
                    ),

                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // TOMBOL TOGGLE (Hanya muncul jika Wallet Harian)
                        if (wallet.isMonthly)
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () async {
                                final updatedCategory = category.copyWith(
                                  isWeekly: !category.isWeekly,
                                );
                                await ref.read(updateCategoryProvider)(
                                  updatedCategory,
                                );
                                ref.invalidate(categoryListProvider);
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: category.isWeekly
                                      ? Colors.teal.shade50
                                      : Colors.blue.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: category.isWeekly
                                        ? Colors.teal
                                        : Colors.blue,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      category.isWeekly
                                          ? Icons.calendar_view_week
                                          : Icons.calendar_view_month,
                                      size: 14,
                                      color: category.isWeekly
                                          ? Colors.teal
                                          : Colors.blue,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      category.isWeekly
                                          ? 'Mingguan'
                                          : 'Bulanan',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: category.isWeekly
                                            ? Colors.teal
                                            : Colors.blue,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                        const SizedBox(height: 4),

                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            statusText,
                            style: TextStyle(
                              color: statusColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                Stack(
                  alignment: Alignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: progressValue,
                        backgroundColor: Colors.grey[200],
                        color: statusColor,
                        minHeight: 20,
                      ),
                    ),
                    Text(
                      '${(percentage * 100).toInt()}%',
                      style: TextStyle(
                        color: percentTextColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${_formatNumber(expense)} / ${_formatNumber(limit)}',
                      style: TextStyle(
                        color: Colors.grey[800],
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      remaining < 0
                          ? 'Over: ${_formatNumber(remaining.abs())}'
                          : 'Sisa: ${_formatNumber(remaining)}',
                      style: TextStyle(
                        color: remaining < 0 ? Colors.red : Colors.grey[600],
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatNumber(int number) {
    return NumberFormat.decimalPattern('id_ID').format(number);
  }

  String _formatRupiah(int amount) {
    return NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    ).format(amount);
  }
}
