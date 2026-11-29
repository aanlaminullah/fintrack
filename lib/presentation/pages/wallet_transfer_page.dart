import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/utils/app_icons.dart';
import '../../core/utils/currency_formatter.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/funding_source.dart';
import '../../domain/entities/wallet.dart';
import '../../domain/entities/wallet_transfer.dart';
import '../providers/carryover_provider.dart';
import '../providers/category_provider.dart';
import '../providers/funding_source_provider.dart';
import '../providers/wallet_provider.dart';
import '../providers/wallet_transfer_provider.dart';

class WalletTransferPage extends ConsumerStatefulWidget {
  final Wallet? initialFromWallet;
  final int? initialAmount;
  final String? initialNote;
  final bool isCarryoverSettlement;
  final WalletTransfer? transferToEdit;

  const WalletTransferPage({
    super.key,
    this.initialFromWallet,
    this.initialAmount,
    this.initialNote,
    this.isCarryoverSettlement = false,
    this.transferToEdit,
  });

  @override
  ConsumerState<WalletTransferPage> createState() => _WalletTransferPageState();
}

class _WalletTransferPageState extends ConsumerState<WalletTransferPage> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  final _scrollController = ScrollController();

  WalletTransfer? _editingTransfer;
  Wallet? _fromWallet;
  Wallet? _toWallet;
  String _allocationSelection = 'flex'; // 'flex' | 'none' | 'cat_<id>'
  bool _moveFundingSource = false;
  FundingSource? _fromFundingSource;
  FundingSource? _toFundingSource;
  DateTime _selectedDate = DateTime.now();
  bool _initialized = false;

  bool get _isEditing => _editingTransfer != null;

  String get _resolvedBudgetMode {
    if (_allocationSelection.startsWith('cat_')) return 'category';
    return _allocationSelection;
  }

  int? get _resolvedCategoryId {
    if (!_allocationSelection.startsWith('cat_')) return null;
    return int.tryParse(_allocationSelection.substring(4));
  }

  @override
  void initState() {
    super.initState();
    if (widget.transferToEdit != null) {
      _applyTransferToForm(widget.transferToEdit!, scrollToTop: false);
    } else {
      if (widget.initialAmount != null && widget.initialAmount! > 0) {
        _amountController.text = formatNumberId(widget.initialAmount!);
      }
      if (widget.initialNote != null && widget.initialNote!.isNotEmpty) {
        _noteController.text = widget.initialNote!;
      }
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _applyTransferToForm(
    WalletTransfer tr, {
    bool scrollToTop = true,
  }) {
    _editingTransfer = tr;
    _amountController.text = formatNumberId(tr.amount);
    _noteController.text = tr.note ?? '';
    _selectedDate = tr.date;

    if (tr.toBudgetMode == 'category' && tr.toCategoryId != null) {
      _allocationSelection = 'cat_${tr.toCategoryId}';
    } else if (tr.toBudgetMode == 'none') {
      _allocationSelection = 'none';
    } else {
      _allocationSelection = 'flex';
    }

    _moveFundingSource =
        tr.fromFundingSourceId != null && tr.toFundingSourceId != null;

    final wallets = ref.read(walletListProvider).value ?? [];
    final sources = ref.read(fundingSourceListProvider).value ?? [];

    _fromWallet = _findWalletById(wallets, tr.fromWalletId) ?? tr.fromWallet;
    _toWallet = _findWalletById(wallets, tr.toWalletId) ?? tr.toWallet;
    _fromFundingSource = tr.fromFundingSourceId != null
        ? (_findSourceById(sources, tr.fromFundingSourceId!) ??
              tr.fromFundingSource)
        : null;
    _toFundingSource = tr.toFundingSourceId != null
        ? (_findSourceById(sources, tr.toFundingSourceId!) ??
              tr.toFundingSource)
        : null;
    _initialized = true;

    if (scrollToTop && _scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  Wallet? _findWalletById(List<Wallet> list, int id) {
    for (final w in list) {
      if (w.id == id) return w;
    }
    return null;
  }

  FundingSource? _findSourceById(List<FundingSource> list, int id) {
    for (final s in list) {
      if (s.id == id) return s;
    }
    return null;
  }

  void _cancelEdit() {
    setState(() {
      _editingTransfer = null;
      _amountController.clear();
      _noteController.clear();
      _toWallet = null;
      _allocationSelection = 'flex';
      _moveFundingSource = false;
      _fromFundingSource = null;
      _toFundingSource = null;
      _selectedDate = DateTime.now();
    });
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

  Future<bool> _confirmWarningDialog({
    required String title,
    required String headline,
    required String detail,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Colors.orange),
                const SizedBox(width: 8),
                Text(title),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline,
                  style: const TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(detail),
                const SizedBox(height: 10),
                const Text('Apakah Anda yakin tetap ingin melanjutkan?'),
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
                  'Tetap Lanjutkan',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _submitData() async {
    if (!_formKey.currentState!.validate()) return;

    if (_fromWallet == null || _toWallet == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih wallet asal dan tujuan!')),
      );
      return;
    }

    if (_fromWallet!.id == _toWallet!.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Wallet asal dan tujuan tidak boleh sama!'),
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

    if (_moveFundingSource) {
      if (_fromFundingSource == null || _toFundingSource == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pilih sumber dana asal dan tujuan!'),
          ),
        );
        return;
      }
      if (_fromFundingSource!.id == _toFundingSource!.id) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Sumber dana asal & tujuan sama; matikan opsi pindah sumber dana jika tidak perlu.',
            ),
          ),
        );
        return;
      }
    }

    final walletBalances = await ref.read(walletBalancesProvider.future);
    int fromBalance = walletBalances[_fromWallet!.id] ?? 0;
    if (_editingTransfer != null &&
        _editingTransfer!.fromWalletId == _fromWallet!.id) {
      fromBalance += _editingTransfer!.amount;
    }

    if (amount > fromBalance) {
      if (!mounted) return;
      final proceed = await _confirmWarningDialog(
        title: 'Peringatan Saldo Wallet',
        headline: 'Saldo ${_fromWallet!.name} tidak cukup!',
        detail: 'Saldo tersedia: ${formatRupiah(fromBalance)}',
      );
      if (!proceed) return;
    }

    if (_moveFundingSource && _fromFundingSource != null) {
      final fsBalances = await ref.read(fundingSourceBalancesProvider.future);
      int fsBalance = fsBalances[_fromFundingSource!.id] ?? 0;
      if (_editingTransfer != null &&
          _editingTransfer!.fromFundingSourceId == _fromFundingSource!.id &&
          _editingTransfer!.toFundingSourceId != null &&
          _editingTransfer!.fromFundingSourceId !=
              _editingTransfer!.toFundingSourceId) {
        fsBalance += _editingTransfer!.amount;
      }
      if (amount > fsBalance) {
        if (!mounted) return;
        final proceed = await _confirmWarningDialog(
          title: 'Peringatan Sumber Dana',
          headline: 'Saldo ${_fromFundingSource!.name} tidak cukup!',
          detail: 'Saldo tersedia: ${formatRupiah(fsBalance)}',
        );
        if (!proceed) return;
      }
    }

    try {
      final noteText = _noteController.text.trim();
      final notifier = ref.read(walletTransferListProvider.notifier);

      if (_isEditing) {
        await notifier.updateTransfer(
          id: _editingTransfer!.id!,
          fromWalletId: _fromWallet!.id!,
          toWalletId: _toWallet!.id!,
          fromFundingSourceId:
              _moveFundingSource ? _fromFundingSource?.id : null,
          toFundingSourceId: _moveFundingSource ? _toFundingSource?.id : null,
          amount: amount,
          date: _selectedDate,
          note: noteText.isEmpty ? null : noteText,
          isCarryoverSettlement: _editingTransfer!.isCarryoverSettlement,
          toBudgetMode: _resolvedBudgetMode,
          toCategoryId: _resolvedCategoryId,
        );

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perubahan transfer disimpan!')),
        );
        if (widget.transferToEdit != null) {
          Navigator.pop(context, true);
          return;
        }
        _cancelEdit();
      } else {
        final transferId = await notifier.addTransfer(
          fromWalletId: _fromWallet!.id!,
          toWalletId: _toWallet!.id!,
          fromFundingSourceId:
              _moveFundingSource ? _fromFundingSource?.id : null,
          toFundingSourceId: _moveFundingSource ? _toFundingSource?.id : null,
          amount: amount,
          date: _selectedDate,
          note: noteText.isEmpty ? null : noteText,
          isCarryoverSettlement: widget.isCarryoverSettlement,
          toBudgetMode: _resolvedBudgetMode,
          toCategoryId: _resolvedCategoryId,
        );

        if (widget.isCarryoverSettlement) {
          await ref
              .read(carryoverSettlementProvider.notifier)
              .recordTransferSettlement(
                amount: amount,
                walletTransferId: transferId,
              );
        }

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Transfer antar wallet berhasil dicatat!'),
          ),
        );

        if (widget.isCarryoverSettlement) {
          Navigator.pop(context, true);
          return;
        }

        _amountController.clear();
        _noteController.clear();
        setState(() {
          _toWallet = null;
          _allocationSelection = 'flex';
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _confirmDeleteTransfer(int id) async {
    final confirm =
        await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Hapus Transfer?'),
            content: const Text(
              'Riwayat transfer ini akan dihapus dan saldo kedua wallet akan dikembalikan.',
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
      if (_editingTransfer?.id == id) {
        _cancelEdit();
      }
      await ref.read(walletTransferListProvider.notifier).deleteTransfer(id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Transfer dihapus')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final walletsAsync = ref.watch(walletListProvider);
    final walletBalances = ref.watch(walletBalancesProvider).value ?? {};
    final fundingSourcesAsync = ref.watch(fundingSourceListProvider);
    final fundingBalances = ref.watch(fundingSourceBalancesProvider).value ?? {};
    final transfersAsync = ref.watch(walletTransferListProvider);
    final selectedWallet = ref.watch(selectedWalletProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing ? 'Edit Transfer Wallet' : 'Transfer Antar Wallet',
        ),
        actions: [
          if (_isEditing && widget.transferToEdit == null)
            TextButton(
              onPressed: _cancelEdit,
              child: const Text('Batal Edit'),
            ),
        ],
      ),
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_isEditing)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.indigo.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.indigo.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.edit_note, color: Colors.indigo),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Mode edit aktif: ubah data di bawah lalu tekan Simpan Perubahan.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                    if (widget.transferToEdit == null)
                      TextButton(
                        onPressed: _cancelEdit,
                        child: const Text('Batal'),
                      ),
                  ],
                ),
              )
            else if (widget.isCarryoverSettlement)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.teal.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.teal.withValues(alpha: 0.3)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.savings_outlined, color: Colors.teal),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Alokasi sisa saldo bulan lalu: pilih wallet tujuan (misal Tabungan) untuk memindahkan dana.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  walletsAsync.when(
                    data: (wallets) {
                      final activeWallets =
                          wallets.where((w) => w.isActive).toList();
                      // Ensure any edited wallet remains selectable even if inactive.
                      final walletOptions = List<Wallet>.from(activeWallets);
                      for (final selected in [_fromWallet, _toWallet]) {
                        if (selected != null &&
                            !walletOptions.any((w) => w.id == selected.id)) {
                          walletOptions.add(selected);
                        }
                      }

                      if (!_initialized && walletOptions.isNotEmpty) {
                        _initialized = true;
                        final preferred =
                            widget.initialFromWallet ?? selectedWallet;
                        if (preferred != null) {
                          final match = walletOptions.where(
                            (w) => w.id == preferred.id,
                          );
                          if (match.isNotEmpty) {
                            _fromWallet = match.first;
                          }
                        }
                      } else if (_initialized) {
                        if (_fromWallet != null) {
                          _fromWallet = _findWalletById(
                                walletOptions,
                                _fromWallet!.id!,
                              ) ??
                              _fromWallet;
                        }
                        if (_toWallet != null) {
                          _toWallet = _findWalletById(
                                walletOptions,
                                _toWallet!.id!,
                              ) ??
                              _toWallet;
                        }
                      }

                      return Column(
                        children: [
                          DropdownButtonFormField<Wallet>(
                            initialValue: _fromWallet,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Dari Wallet',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              prefixIcon: const Icon(Icons.arrow_upward),
                            ),
                            items: walletOptions.map((w) {
                              final bal = walletBalances[w.id] ?? 0;
                              return DropdownMenuItem(
                                value: w,
                                child: Text(
                                  '${w.name} (${formatRupiah(bal)})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            onChanged: (value) =>
                                setState(() => _fromWallet = value),
                            validator: (value) =>
                                value == null ? 'Pilih wallet asal' : null,
                          ),
                          const SizedBox(height: 8),
                          Center(
                            child: IconButton.filledTonal(
                              tooltip: 'Tukar Wallet Asal & Tujuan',
                              onPressed: () {
                                setState(() {
                                  final tmp = _fromWallet;
                                  _fromWallet = _toWallet;
                                  _toWallet = tmp;
                                  _allocationSelection = 'flex';
                                });
                              },
                              icon: const Icon(Icons.swap_vert),
                            ),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<Wallet>(
                            initialValue: _toWallet,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Ke Wallet',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              prefixIcon: const Icon(Icons.arrow_downward),
                            ),
                            items: walletOptions.map((w) {
                              final bal = walletBalances[w.id] ?? 0;
                              return DropdownMenuItem(
                                value: w,
                                child: Text(
                                  '${w.name} (${formatRupiah(bal)})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            onChanged: (value) => setState(() {
                              _toWallet = value;
                              _allocationSelection = 'flex';
                            }),
                            validator: (value) =>
                                value == null ? 'Pilih wallet tujuan' : null,
                          ),
                          const SizedBox(height: 16),
                          _buildAllocationDropdown(),
                        ],
                      );
                    },
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (err, _) => Text('Error: $err'),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _amountController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    decoration: InputDecoration(
                      labelText: 'Nominal (Rp)',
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
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      children: [
                        SwitchListTile(
                          title: const Text(
                            'Sekaligus pindahkan Sumber Dana?',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            'Aktifkan hanya jika uang fisiknya juga pindah rekening/kas',
                            style: TextStyle(fontSize: 12),
                          ),
                          value: _moveFundingSource,
                          onChanged: (val) =>
                              setState(() => _moveFundingSource = val),
                        ),
                        if (_moveFundingSource)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                            child: fundingSourcesAsync.when(
                              data: (sources) {
                                final activeSources =
                                    sources.where((fs) => fs.isActive).toList();
                                final sourceOptions = List<FundingSource>.from(
                                  activeSources,
                                );
                                for (final sel in [
                                  _fromFundingSource,
                                  _toFundingSource,
                                ]) {
                                  if (sel != null &&
                                      !sourceOptions.any(
                                        (s) => s.id == sel.id,
                                      )) {
                                    sourceOptions.add(sel);
                                  }
                                }
                                if (_fromFundingSource != null) {
                                  _fromFundingSource = _findSourceById(
                                        sourceOptions,
                                        _fromFundingSource!.id!,
                                      ) ??
                                      _fromFundingSource;
                                }
                                if (_toFundingSource != null) {
                                  _toFundingSource = _findSourceById(
                                        sourceOptions,
                                        _toFundingSource!.id!,
                                      ) ??
                                      _toFundingSource;
                                }

                                return Column(
                                  children: [
                                    DropdownButtonFormField<FundingSource>(
                                      initialValue: _fromFundingSource,
                                      isExpanded: true,
                                      decoration: InputDecoration(
                                        labelText: 'Dari Sumber Dana',
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      items: sourceOptions.map((fs) {
                                        final bal = fundingBalances[fs.id] ?? 0;
                                        return DropdownMenuItem(
                                          value: fs,
                                          child: Text(
                                            '${fs.name} (${formatRupiah(bal)})',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        );
                                      }).toList(),
                                      onChanged: (val) => setState(
                                        () => _fromFundingSource = val,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    DropdownButtonFormField<FundingSource>(
                                      initialValue: _toFundingSource,
                                      isExpanded: true,
                                      decoration: InputDecoration(
                                        labelText: 'Ke Sumber Dana',
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      items: sourceOptions.map((fs) {
                                        final bal = fundingBalances[fs.id] ?? 0;
                                        return DropdownMenuItem(
                                          value: fs,
                                          child: Text(
                                            '${fs.name} (${formatRupiah(bal)})',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        );
                                      }).toList(),
                                      onChanged: (val) => setState(
                                        () => _toFundingSource = val,
                                      ),
                                    ),
                                  ],
                                );
                              },
                              loading: () => const CircularProgressIndicator(),
                              error: (e, _) => Text('Error: $e'),
                            ),
                          ),
                      ],
                    ),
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
                      hintText: 'Misal: Sisihkan sisa saldo akhir bulan',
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
                      onPressed: _submitData,
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            _isEditing ? Colors.indigo : Colors.teal,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        _isEditing
                            ? 'Simpan Perubahan'
                            : 'Simpan Transfer Wallet',
                        style: const TextStyle(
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
              'Riwayat Transfer Antar Wallet',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 12),
            transfersAsync.when(
              data: (transfers) {
                if (transfers.isEmpty) {
                  return const Text('Belum ada riwayat transfer antar wallet');
                }
                return ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: transfers.length,
                  itemBuilder: (context, index) {
                    final tr = transfers[index];
                    final isSelected = _editingTransfer?.id == tr.id;
                    final sourceInfo = (tr.fromFundingSource != null &&
                            tr.toFundingSource != null)
                        ? '\nSumber dana: ${tr.fromFundingSource!.name} → ${tr.toFundingSource!.name}'
                        : '';
                    final allocLabel = switch (tr.toBudgetMode) {
                      'category' => tr.toCategory?.name ?? 'Terhapus',
                      'none' => 'Saldo saja',
                      _ => 'Flex Budget',
                    };
                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isSelected
                          ? Colors.indigo.withValues(alpha: 0.06)
                          : null,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(
                          color:
                              isSelected ? Colors.indigo : Colors.grey.shade200,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ListTile(
                        onTap: () => setState(() => _applyTransferToForm(tr)),
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.indigo.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.swap_horiz,
                            color: Colors.indigo,
                          ),
                        ),
                        title: Text(
                          '${tr.fromWallet?.name ?? '-'}  →  ${tr.toWallet?.name ?? '-'}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${formatDate(tr.date)} • $allocLabel${tr.note != null ? ' • ${tr.note}' : ''}$sourceInfo',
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
                              onPressed: () => _confirmDeleteTransfer(tr.id!),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Text('Error: $err'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAllocationDropdown() {
    final toWalletId = _toWallet?.id;
    final categoriesAsync = toWalletId != null
        ? ref.watch(expenseCategoriesByWalletProvider(toWalletId))
        : const AsyncValue<List<Category>>.data([]);

    final expenseCategories = categoriesAsync.value ?? [];
    final validValues = <String>{
      'flex',
      'none',
      ...expenseCategories
          .where((c) => c.id != null)
          .map((c) => 'cat_${c.id!}'),
    };
    final currentValue = validValues.contains(_allocationSelection)
        ? _allocationSelection
        : 'flex';

    return DropdownButtonFormField<String>(
      key: ValueKey('alloc_${toWalletId ?? 'none'}_$currentValue'),
      initialValue: currentValue,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Alokasi Anggaran di Wallet Tujuan',
        helperText:
            'Default ke Flex Budget, atau pilih kategori khusus di wallet tujuan',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        prefixIcon: const Icon(Icons.auto_awesome),
      ),
      items: [
        const DropdownMenuItem<String>(
          value: 'flex',
          child: Row(
            children: [
              Icon(Icons.auto_awesome, color: Colors.indigo, size: 18),
              SizedBox(width: 8),
              Text('Flex Budget (Dana Bebas)'),
            ],
          ),
        ),
        ...expenseCategories.where((c) => c.id != null).map(
          (cat) => DropdownMenuItem<String>(
            value: 'cat_${cat.id!}',
            child: Row(
              children: [
                Icon(
                  AppIcons.getIcon(cat.icon),
                  color: Color(cat.color),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    cat.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        const DropdownMenuItem<String>(
          value: 'none',
          child: Row(
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                color: Colors.grey,
                size: 18,
              ),
              SizedBox(width: 8),
              Text('Saldo Saja (Tidak Masuk Anggaran)'),
            ],
          ),
        ),
      ],
      onChanged: (val) {
        if (val != null) {
          setState(() => _allocationSelection = val);
        }
      },
    );
  }
}
