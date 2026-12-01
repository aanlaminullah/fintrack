import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/datasources/local/database_helper.dart';
import '../../domain/entities/wallet.dart';
import 'transaction_provider.dart';
import 'category_provider.dart';
import 'wallet_transfer_provider.dart';

// 1. Provider List Semua Wallet (Sekarang menggunakan AsyncNotifier agar bisa CRUD)
final walletListProvider =
    AsyncNotifierProvider<WalletListNotifier, List<Wallet>>(() {
      return WalletListNotifier();
    });

class WalletListNotifier extends AsyncNotifier<List<Wallet>> {
  @override
  Future<List<Wallet>> build() async {
    return _fetchWallets();
  }

  Future<List<Wallet>> _fetchWallets() async {
    final db = await DatabaseHelper.instance.database;
    final result = await db.query('wallets');
    return result.map((json) => Wallet.fromMap(json)).toList();
  }

  Future<void> addWallet(
    String name,
    bool isMonthly, {
    bool isActive = true,
  }) async {
    final db = await DatabaseHelper.instance.database;

    // 1. Buat Wallet Baru
    int newWalletId = await db.insert('wallets', {
      'name': name,
      'is_monthly': isMonthly ? 1 : 0,
      'is_active': isActive ? 1 : 0,
    });

    // 2. Siapkan Kategori Default untuk Wallet ini
    final List<Map<String, dynamic>> defaultCategories = [
      {
        'name': 'Makan',
        'icon': 'fastfood',
        'color': 0xFFE57373,
        'type': 'expense',
        'budget': 0,
        'is_weekly': 0,
        'wallet_id': newWalletId,
      },
      {
        'name': 'Transport',
        'icon': 'directions_car',
        'color': 0xFF64B5F6,
        'type': 'expense',
        'budget': 0,
        'is_weekly': 0,
        'wallet_id': newWalletId,
      },
      {
        'name': 'Belanja',
        'icon': 'shopping_cart',
        'color': 0xFFFFD54F,
        'type': 'expense',
        'budget': 0,
        'is_weekly': 0,
        'wallet_id': newWalletId,
      },
      {
        'name': 'Hiburan',
        'icon': 'movie',
        'color': 0xFFBA68C8,
        'type': 'expense',
        'budget': 0,
        'is_weekly': 0,
        'wallet_id': newWalletId,
      },
      {
        'name': 'Tagihan',
        'icon': 'receipt',
        'color': 0xFFFF8A65,
        'type': 'expense',
        'budget': 0,
        'is_weekly': 0,
        'wallet_id': newWalletId,
      },
      {
        'name': 'Gaji',
        'icon': 'attach_money',
        'color': 0xFF81C784,
        'type': 'income',
        'budget': 0,
        'is_weekly': 0,
        'wallet_id': newWalletId,
      },
      {
        'name': 'Freelance',
        'icon': 'computer',
        'color': 0xFF4DB6AC,
        'type': 'income',
        'budget': 0,
        'is_weekly': 0,
        'wallet_id': newWalletId,
      },
    ];

    for (var cat in defaultCategories) {
      await db.insert('categories', cat);
    }

    // Refresh list wallet
    state = AsyncValue.data(await _fetchWallets());
  }

  Future<void> updateWallet(Wallet wallet) async {
    final db = await DatabaseHelper.instance.database;
    await db.update(
      'wallets',
      wallet.toMap(),
      where: 'id = ?',
      whereArgs: [wallet.id],
    );

    // Update state selected wallet jika yang diedit adalah yang sedang aktif
    final currentSelected = ref.read(selectedWalletProvider);
    final updatedWallets = await _fetchWallets();
    if (currentSelected?.id == wallet.id) {
      if (!wallet.isActive) {
        // Jika diset tidak aktif, pindah ke wallet aktif pertama
        final activeWallets = updatedWallets.where((w) => w.isActive).toList();
        ref.read(selectedWalletProvider.notifier).selectWallet(
          activeWallets.isNotEmpty ? activeWallets.first : wallet,
        );
      } else {
        ref.read(selectedWalletProvider.notifier).selectWallet(wallet);
      }
    }

    state = AsyncValue.data(updatedWallets);
  }

  Future<void> deleteWallet(int id) async {
    final db = await DatabaseHelper.instance.database;
    // Berkat ON DELETE CASCADE di database_helper, kategori dan transaksi terkait akan otomatis terhapus
    await db.delete('wallets', where: 'id = ?', whereArgs: [id]);

    final updatedWallets = await _fetchWallets();
    state = AsyncValue.data(updatedWallets);

    // Jika wallet yang dihapus adalah wallet yang sedang aktif, pindah ke wallet pertama
    final currentSelected = ref.read(selectedWalletProvider);
    if (currentSelected?.id == id && updatedWallets.isNotEmpty) {
      final activeWallets = updatedWallets.where((w) => w.isActive).toList();
      ref
          .read(selectedWalletProvider.notifier)
          .selectWallet(activeWallets.isNotEmpty ? activeWallets.first : updatedWallets.first);
      ref.invalidate(transactionListProvider);
      ref.invalidate(dashboardSummaryProvider);
      ref.invalidate(categoryListProvider);
    }
  }
}

// 2. Provider Wallet yang SEDANG DIPILIH (State)
class SelectedWalletNotifier extends Notifier<Wallet?> {
  @override
  Wallet? build() {
    return null;
  }

  Future<void> loadInitial() async {
    final db = await DatabaseHelper.instance.database;
    final result = await db.query('wallets', where: 'is_active = 1');
    if (result.isNotEmpty) {
      state = Wallet.fromMap(result.first);
    } else {
      // Fallback if no active wallet is found
      final allResult = await db.query('wallets');
      if (allResult.isNotEmpty) {
        state = Wallet.fromMap(allResult.first);
      }
    }
  }

  void selectWallet(Wallet wallet) {
    state = wallet;
  }
}

final selectedWalletProvider =
    NotifierProvider<SelectedWalletNotifier, Wallet?>(
      SelectedWalletNotifier.new,
    );

/// Computes the all-time balance of every wallet: (income - expense) + transfer_in - transfer_out.
final walletBalancesProvider = FutureProvider<Map<int, int>>((ref) async {
  ref.watch(walletListProvider);
  ref.watch(transactionListProvider);
  ref.watch(walletTransferListProvider);

  final db = await DatabaseHelper.instance.database;
  final result = await db.rawQuery('''
    SELECT
      w.id,
      COALESCE((SELECT SUM(amount) FROM transactions WHERE wallet_id = w.id AND type = 'income'), 0)
        - COALESCE((SELECT SUM(amount) FROM transactions WHERE wallet_id = w.id AND type = 'expense'), 0)
        + COALESCE((SELECT SUM(amount) FROM wallet_transfers WHERE to_wallet_id = w.id), 0)
        - COALESCE((SELECT SUM(amount) FROM wallet_transfers WHERE from_wallet_id = w.id), 0)
        AS current_balance
    FROM wallets w
  ''');

  final Map<int, int> balances = {};
  for (final row in result) {
    balances[row['id'] as int] = (row['current_balance'] as int?) ?? 0;
  }
  return balances;
});
