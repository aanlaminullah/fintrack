import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/utils/app_icons.dart';
import '../../core/utils/budget_calculator.dart';
import '../../core/utils/currency_formatter.dart';
import '../../domain/entities/category.dart';
import '../providers/category_budget_transfer_provider.dart';
import '../providers/category_provider.dart';
import '../providers/flex_budget_provider.dart';
import '../providers/wallet_provider.dart';

class CategoryBudgetTransferPage extends ConsumerStatefulWidget {
  final Category? initialFromCategory;
  final Category? initialToCategory;

  const CategoryBudgetTransferPage({
    super.key,
    this.initialFromCategory,
    this.initialToCategory,
  });

  @override
  ConsumerState<CategoryBudgetTransferPage> createState() =>
      _CategoryBudgetTransferPageState();
}

class _CategoryBudgetTransferPageState
    extends ConsumerState<CategoryBudgetTransferPage> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  int? _fromCategoryId;
  int? _toCategoryId;
  DateTime _selectedDate = DateTime.now();
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _amountController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _presentDatePicker() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _promptLeaveRemainingAmount(int currentRemaining) async {
    final leaveController = TextEditingController(text: '20.000');
    final leaveValue = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sisakan Anggaran'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sisa saat ini: ${formatRupiah(currentRemaining)}'),
            const SizedBox(height: 12),
            TextField(
              controller: leaveController,
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsSeparatorInputFormatter()],
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Nominal yang ingin disisakan (Rp)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              final leave = parseFormattedAmount(leaveController.text);
              Navigator.pop(ctx, leave);
            },
            child: const Text('Hitung Transfer'),
          ),
        ],
      ),
    );

    if (leaveValue == null) return;
    final transferAmount = currentRemaining - leaveValue;
    if (transferAmount <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nominal yang disisakan harus lebih kecil dari sisa!'),
          ),
        );
      }
      return;
    }
    _amountController.text = formatNumberId(transferAmount);
  }

  Future<void> _submitData(Map<int, CategoryBudgetSummary> summaries) async {
    if (!_formKey.currentState!.validate()) return;

    if (_fromCategoryId == null || _toCategoryId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih kategori asal dan tujuan!')),
      );
      return;
    }
    if (_fromCategoryId == _toCategoryId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Kategori asal dan tujuan tidak boleh sama!'),
        ),
      );
      return;
    }

    final amount = parseFormattedAmount(_amountController.text);
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nominal harus lebih dari 0')),
      );
      return;
    }

    final fromSummary = summaries[_fromCategoryId];
    final fromRemaining = fromSummary?.remaining ?? 0;

    if (amount > fromRemaining) {
      final proceed =
          await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: Colors.orange),
                  SizedBox(width: 8),
                  Text('Melebihi Sisa Anggaran'),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sisa anggaran ${fromSummary?.category.name ?? ''} hanya ${formatRupiah(fromRemaining)}.',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Jika dilanjutkan, kategori asal akan berstatus Over Budget.',
                  ),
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
                    'Tetap Pindahkan',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ) ??
          false;
      if (!proceed) return;
    }

    try {
      final noteText = _noteController.text.trim();
      await ref
          .read(categoryBudgetTransferListProvider.notifier)
          .addTransfer(
            fromCategoryId: _fromCategoryId!,
            toCategoryId: _toCategoryId!,
            amount: amount,
            date: _selectedDate,
            note: noteText.isEmpty ? null : noteText,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Transfer anggaran kategori berhasil dicatat!'),
        ),
      );
      _amountController.clear();
      _noteController.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _confirmDelete(int id) async {
    final confirm =
        await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Batalkan Transfer Anggaran?'),
            content: const Text(
              'Anggaran kedua kategori akan kembali seperti sebelum transfer ini.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Hapus', style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ) ??
        false;
    if (confirm) {
      await ref
          .read(categoryBudgetTransferListProvider.notifier)
          .deleteTransfer(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentWallet = ref.watch(selectedWalletProvider);
    final categoriesAsync = ref.watch(categoryListProvider);
    final summaries = ref.watch(effectiveCategoryBudgetsProvider);
    final flexBudget = ref.watch(flexBudgetCalculationProvider);
    final transfersAsync = ref.watch(categoryBudgetTransferListProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Transfer Anggaran Kategori')),
      body: categoriesAsync.when(
        data: (rawCategories) {
          final expenseCategories = rawCategories
              .cast<Category>()
              .where((c) => c.type == 'expense' && c.id != null)
              .toList();

          final budgetedSources = expenseCategories
              .where((c) => (summaries[c.id]?.effectiveBudget ?? 0) > 0)
              .toList();

          if (!_initialized) {
            _initialized = true;
            if (widget.initialFromCategory?.id != null &&
                budgetedSources.any(
                  (c) => c.id == widget.initialFromCategory!.id,
                )) {
              _fromCategoryId = widget.initialFromCategory!.id;
            }
            if (widget.initialToCategory?.id != null &&
                expenseCategories.any(
                  (c) => c.id == widget.initialToCategory!.id,
                )) {
              _toCategoryId = widget.initialToCategory!.id;
            }
          }

          if (budgetedSources.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Belum ada kategori pengeluaran yang memiliki anggaran di wallet ini.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          final fromSummary =
              _fromCategoryId != null ? summaries[_fromCategoryId!] : null;
          final toSummary =
              _toCategoryId != null ? summaries[_toCategoryId!] : null;
          final amount = parseFormattedAmount(_amountController.text);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (currentWallet != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      currentWallet.isMonthly
                          ? 'Wallet "${currentWallet.name}" (Mode Bulanan: bulan depan otomatis reset ke budget dasar)'
                          : 'Wallet "${currentWallet.name}" (Mode Akumulasi)',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                  ),
                Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DropdownButtonFormField<int>(
                        initialValue: _fromCategoryId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Dari Kategori',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon: const Icon(Icons.arrow_upward),
                        ),
                        items: budgetedSources.map((c) {
                          return DropdownMenuItem<int>(
                            value: c.id!,
                            child: _buildCategoryDropdownRow(
                              c,
                              summaries[c.id!],
                              flexBudget: flexBudget,
                            ),
                          );
                        }).toList(),
                        onChanged: (val) =>
                            setState(() => _fromCategoryId = val),
                        validator: (val) =>
                            val == null ? 'Pilih kategori asal' : null,
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: IconButton.filledTonal(
                          tooltip: 'Tukar Kategori',
                          onPressed: () {
                            if (_toCategoryId != null &&
                                !budgetedSources.any(
                                  (c) => c.id == _toCategoryId,
                                )) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Kategori tujuan belum punya anggaran untuk dijadikan sumber.',
                                  ),
                                ),
                              );
                              return;
                            }
                            setState(() {
                              final tmp = _fromCategoryId;
                              _fromCategoryId = _toCategoryId;
                              _toCategoryId = tmp;
                            });
                          },
                          icon: const Icon(Icons.swap_vert),
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<int>(
                        initialValue: _toCategoryId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Ke Kategori',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon: const Icon(Icons.arrow_downward),
                        ),
                        items: expenseCategories.map((c) {
                          return DropdownMenuItem<int>(
                            value: c.id!,
                            child: _buildCategoryDropdownRow(
                              c,
                              summaries[c.id!],
                              flexBudget: flexBudget,
                            ),
                          );
                        }).toList(),
                        onChanged: (val) => setState(() => _toCategoryId = val),
                        validator: (val) =>
                            val == null ? 'Pilih kategori tujuan' : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _amountController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [ThousandsSeparatorInputFormatter()],
                        decoration: InputDecoration(
                          labelText: 'Nominal Dipindahkan (Rp)',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon: const Icon(Icons.attach_money),
                        ),
                        validator: (val) {
                          if (val == null || val.isEmpty) {
                            return 'Nominal wajib diisi';
                          }
                          if (parseFormattedAmount(val) <= 0) {
                            return 'Nominal harus lebih dari 0';
                          }
                          return null;
                        },
                      ),
                      if (fromSummary != null && fromSummary.remaining > 0) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            ActionChip(
                              label: Text(
                                'Semua Sisa (${formatRupiah(fromSummary.remaining)})',
                                style: const TextStyle(fontSize: 12),
                              ),
                              onPressed: () {
                                _amountController.text =
                                    formatNumberId(fromSummary.remaining);
                              },
                            ),
                            ActionChip(
                              label: const Text(
                                'Sisakan...',
                                style: TextStyle(fontSize: 12),
                              ),
                              onPressed: () => _promptLeaveRemainingAmount(
                                fromSummary.remaining,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (fromSummary != null &&
                          toSummary != null &&
                          amount > 0) ...[
                        const SizedBox(height: 14),
                        _buildPreviewCard(fromSummary, toSummary, amount),
                      ],
                      const SizedBox(height: 16),
                      InkWell(
                        onTap: _presentDatePicker,
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'Tanggal Berlaku',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            prefixIcon: const Icon(Icons.calendar_today),
                          ),
                          child: Text(
                            DateFormat('dd MMMM yyyy', 'id_ID')
                                .format(_selectedDate),
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _noteController,
                        decoration: InputDecoration(
                          labelText: 'Catatan (Opsional)',
                          hintText: 'Misal: Sisa bensin dialihkan ke makan',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon: const Icon(Icons.note_alt_outlined),
                        ),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          onPressed: () => _submitData(summaries),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.teal,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Pindahkan Anggaran',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Riwayat Transfer Anggaran',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 12),
                transfersAsync.when(
                  data: (transfers) {
                    if (transfers.isEmpty) {
                      return const Text(
                        'Belum ada riwayat transfer anggaran di wallet ini',
                      );
                    }
                    return ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: transfers.length,
                      itemBuilder: (context, index) {
                        final tr = transfers[index];
                        return Card(
                          elevation: 0,
                          margin: const EdgeInsets.only(bottom: 8),
                          shape: RoundedRectangleBorder(
                            side: BorderSide(color: Colors.grey.shade200),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListTile(
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.teal.withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.swap_horiz,
                                color: Colors.teal,
                              ),
                            ),
                            title: Text(
                              '${tr.fromCategory?.name ?? '-'}  →  ${tr.toCategory?.name ?? '-'}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${formatDate(tr.date)}${tr.note != null ? ' • ${tr.note}' : ''}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  formatRupiah(tr.amount),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.red,
                                    size: 20,
                                  ),
                                  onPressed: () => _confirmDelete(tr.id!),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (err, _) => Text('Error: $err'),
                ),
              ],
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error: $err')),
      ),
    );
  }

  Widget _buildCategoryDropdownRow(
    Category category,
    CategoryBudgetSummary? summary, {
    required FlexBudgetState flexBudget,
  }) {
    return Row(
      children: [
        Icon(
          AppIcons.getIcon(category.icon),
          color: Color(category.color),
          size: 18,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            category.name,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        _buildStatusBadge(summary, flexBudget),
      ],
    );
  }

  Widget _buildStatusBadge(
    CategoryBudgetSummary? summary,
    FlexBudgetState flexBudget,
  ) {
    final hasBudget = (summary?.effectiveBudget ?? 0) > 0;
    final String label;
    final Color textColor;
    final Color bgColor;

    if (hasBudget) {
      final limit = summary!.activePeriodLimit;
      final remaining = summary.remaining;
      final ratio = limit > 0 ? summary.spent / limit : 1.0;

      label = summary.isWeeklyActive
          ? '${formatCompactNumber(remaining)}/mg'
          : formatCompactNumber(remaining);

      if (remaining <= 0 || ratio >= 1.0) {
        textColor = Colors.red[700]!;
        bgColor = Colors.red.withValues(alpha: 0.12);
      } else if (ratio >= 0.75) {
        textColor = Colors.amber[900]!;
        bgColor = Colors.amber.withValues(alpha: 0.22);
      } else {
        textColor = Colors.green[700]!;
        bgColor = Colors.green.withValues(alpha: 0.12);
      }
    } else {
      final flexRem = flexBudget.remaining;
      label = 'Flex ${formatCompactNumber(flexRem)}';
      if (flexRem <= 0 || flexBudget.percentage >= 1.0) {
        textColor = Colors.red[700]!;
        bgColor = Colors.red.withValues(alpha: 0.12);
      } else if (flexBudget.percentage >= 0.75) {
        textColor = Colors.amber[900]!;
        bgColor = Colors.amber.withValues(alpha: 0.22);
      } else {
        textColor = Colors.green[700]!;
        bgColor = Colors.green.withValues(alpha: 0.12);
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: textColor,
        ),
      ),
    );
  }

  Widget _buildPreviewCard(
    CategoryBudgetSummary fromSummary,
    CategoryBudgetSummary toSummary,
    int amount,
  ) {
    final fromAfter = fromSummary.remaining - amount;
    final toAfter = toSummary.remaining + amount;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.teal.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.teal.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pratinjau Perubahan Sisa Anggaran',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.teal,
            ),
          ),
          const SizedBox(height: 8),
          _previewRow(
            fromSummary.category.name,
            fromSummary.remaining,
            fromAfter,
          ),
          const SizedBox(height: 4),
          _previewRow(toSummary.category.name, toSummary.remaining, toAfter),
        ],
      ),
    );
  }

  Widget _previewRow(String name, int before, int after) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            name,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          '${formatRupiah(before)} → ',
          style: TextStyle(fontSize: 12, color: Colors.grey[700]),
        ),
        Text(
          formatRupiah(after),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: after < 0 ? Colors.red : Colors.teal[800],
          ),
        ),
      ],
    );
  }
}
