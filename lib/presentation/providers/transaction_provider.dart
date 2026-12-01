import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/datasources/local/database_helper.dart';
import '../../domain/entities/transaction.dart';
import '../../domain/entities/wallet_transfer.dart';
import '../../data/models/transaction_model.dart';
import 'wallet_provider.dart';
import 'funding_source_provider.dart';
import 'auto_backup_provider.dart';
import 'wallet_transfer_provider.dart';

// --- 1. PROVIDER LIST TRANSAKSI UTAMA ---
final transactionListProvider =
    AsyncNotifierProvider<TransactionList, List<Transaction>>(() {
      return TransactionList();
    });

class TransactionList extends AsyncNotifier<List<Transaction>> {
  @override
  Future<List<Transaction>> build() async {
    // 1. Dengarkan perubahan pada Wallet yang dipilih
    final currentWallet = ref.watch(selectedWalletProvider);

    // 2. Jika belum ada wallet yang dipilih, kembalikan list kosong
    if (currentWallet == null) return [];

    // 3. Ambil transaksi milik wallet tersebut
    return _fetchTransactions(currentWallet.id!);
  }

  Future<List<Transaction>> _fetchTransactions(int walletId) async {
    final db = await DatabaseHelper.instance.database;

    // PERBAIKAN: Menggunakan rawQuery dengan LEFT JOIN agar Icon & Warna Kategori MUNCUL
    final result = await db.rawQuery(
      '''
      SELECT t.id, t.title, t.amount, t.date, t.type, t.category_id, t.note, t.wallet_id, t.funding_source_id,
             c.name as category_name, c.icon as category_icon, c.color as category_color, c.type as category_type
      FROM transactions t
      LEFT JOIN categories c ON t.category_id = c.id
      WHERE t.wallet_id = ?
      ORDER BY t.date DESC
    ''',
      [walletId],
    );

    return result.map((json) => TransactionModel.fromMap(json)).toList();
  }

  Future<void> addTransaction(Transaction transaction) async {
    final currentWallet = ref.read(selectedWalletProvider);
    if (currentWallet == null) return;

    final db = await DatabaseHelper.instance.database;

    final transactionModel = TransactionModel(
      id: transaction.id,
      title: transaction.title,
      amount: transaction.amount,
      type: transaction.type,
      categoryId: transaction.categoryId,
      date: transaction.date,
      note: transaction.note,
      fundingSourceId: transaction.fundingSourceId,
    );

    final Map<String, dynamic> data = transactionModel.toJson();
    data['wallet_id'] = currentWallet.id; // Set pemilik wallet

    await db.insert('transactions', data);

    // Refresh state
    state = AsyncValue.data(await _fetchTransactions(currentWallet.id!));
    ref.invalidate(fundingSourceBalancesProvider);

    // Pemicu backup otomatis berbasis jumlah transaksi
    ref.read(autoBackupProvider.notifier).recordTransactionActivity();
  }

  Future<void> updateTransaction(Transaction transaction) async {
    final currentWallet = ref.read(selectedWalletProvider);
    if (currentWallet == null) return;

    final db = await DatabaseHelper.instance.database;

    final transactionModel = TransactionModel(
      id: transaction.id,
      title: transaction.title,
      amount: transaction.amount,
      type: transaction.type,
      categoryId: transaction.categoryId,
      date: transaction.date,
      note: transaction.note,
      fundingSourceId: transaction.fundingSourceId,
    );

    final Map<String, dynamic> data = transactionModel.toJson();
    data['wallet_id'] = currentWallet.id;

    await db.update(
      'transactions',
      data,
      where: 'id = ?',
      whereArgs: [transaction.id],
    );

    state = AsyncValue.data(await _fetchTransactions(currentWallet.id!));
    ref.invalidate(fundingSourceBalancesProvider);
    ref.read(autoBackupProvider.notifier).recordTransactionActivity();
  }

  Future<void> deleteTransaction(int id) async {
    final currentWallet = ref.read(selectedWalletProvider);
    if (currentWallet == null) return;

    final db = await DatabaseHelper.instance.database;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);

    state = AsyncValue.data(await _fetchTransactions(currentWallet.id!));
    ref.invalidate(fundingSourceBalancesProvider);
    ref.read(autoBackupProvider.notifier).recordTransactionActivity();
  }
}

// --- 2. PROVIDER SUMMARY (Hitung Total Saldo/Pemasukan/Pengeluaran + Transfer Wallet) ---
final dashboardSummaryProvider =
    Provider.autoDispose<AsyncValue<Map<String, int>>>((ref) {
      final transactionsAsync = ref.watch(transactionListProvider);
      final transfersAsync = ref.watch(walletTransferListProvider);
      final currentWallet = ref.watch(selectedWalletProvider);

      return transactionsAsync.whenData((transactions) {
        final isMonthlyWallet = currentWallet?.isMonthly ?? true;
        final walletId = currentWallet?.id;
        final transfers = transfersAsync.value ?? [];

        int totalIncome = 0;
        int totalExpense = 0;
        int monthlyIncome = 0;
        int monthlyExpense = 0;

        final now = DateTime.now();

        for (final t in transactions) {
          if (t.type == 'income') totalIncome += t.amount;
          if (t.type == 'expense') totalExpense += t.amount;

          if (t.date.year == now.year && t.date.month == now.month) {
            if (t.type == 'income') monthlyIncome += t.amount;
            if (t.type == 'expense') monthlyExpense += t.amount;
          }
        }

        int transferIn = 0;
        int transferOut = 0;
        if (walletId != null) {
          for (final tr in transfers) {
            if (tr.toWalletId == walletId) transferIn += tr.amount;
            if (tr.fromWalletId == walletId) transferOut += tr.amount;
          }
        }

        return {
          // Jika bulanan, tampilkan data bulan ini. Jika akumulasi, tampilkan all-time.
          'income': isMonthlyWallet ? monthlyIncome : totalIncome,
          'expense': isMonthlyWallet ? monthlyExpense : totalExpense,
          'total': (totalIncome - totalExpense) + transferIn - transferOut,
          'transferIn': transferIn,
          'transferOut': transferOut,
        };
      });
    });

/// Unified activity item representing either a regular transaction or an inter-wallet transfer.
class WalletActivityItem {
  final DateTime date;
  final Transaction? transaction;
  final WalletTransfer? walletTransfer;
  final bool isIncomingTransfer;

  const WalletActivityItem({
    required this.date,
    this.transaction,
    this.walletTransfer,
    this.isIncomingTransfer = false,
  });

  bool get isTransfer => walletTransfer != null;
}

/// Combines transactions and inter-wallet transfers for the active wallet, newest first.
final walletActivityListProvider =
    Provider.autoDispose<AsyncValue<List<WalletActivityItem>>>((ref) {
      final transactionsAsync = ref.watch(transactionListProvider);
      final transfersAsync = ref.watch(walletTransferListProvider);
      final currentWallet = ref.watch(selectedWalletProvider);

      return transactionsAsync.whenData((transactions) {
        final walletId = currentWallet?.id;
        final transfers = transfersAsync.value ?? [];

        final List<WalletActivityItem> items = [
          for (final t in transactions)
            WalletActivityItem(date: t.date, transaction: t),
        ];

        if (walletId != null) {
          for (final tr in transfers) {
            if (tr.toWalletId == walletId) {
              items.add(
                WalletActivityItem(
                  date: tr.date,
                  walletTransfer: tr,
                  isIncomingTransfer: true,
                ),
              );
            } else if (tr.fromWalletId == walletId) {
              items.add(
                WalletActivityItem(
                  date: tr.date,
                  walletTransfer: tr,
                  isIncomingTransfer: false,
                ),
              );
            }
          }
        }

        items.sort((a, b) => b.date.compareTo(a.date));
        return items;
      });
    });
