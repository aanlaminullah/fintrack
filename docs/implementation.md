# Rencana & Checklist Implementasi Fitur FinTrack

Dokumen ini berisi checklist implementasi terstruktur untuk fitur-fitur baru yang akan dieksekusi pada proyek FinTrack.

> **Catatan Migrasi Database Gabungan:** Karena beberapa fitur menambah tabel baru, `_dbVersion` di `lib/data/datasources/local/database_helper.dart` dinaikkan satu kali dari `7` ke `8` dengan membuat seluruh tabel baru di `_createDB(...)` dan blok `if (oldVersion < 8)` pada `_onUpgrade(...)`.

---

## Fitur 1: Transfer Dana Antar Wallet

Pendekatan: tabel terpisah `wallet_transfers` (selaras dengan `funding_source_transfers`), sehingga mutasi antar wallet tidak mengotori Pie Chart, Budget, maupun Laporan Pemasukan/Pengeluaran riil.

### 1.0 Keputusan Desain (Konfirmasi Awal)
- [x] Mendukung opsi opsional **"Sekaligus pindahkan Sumber Dana?"** (`from_funding_source_id` & `to_funding_source_id`).
- [x] Mutasi transfer antar wallet ditampilkan di daftar **"Transaksi Terakhir"** pada `DashboardPage` melalui `walletActivityListProvider`.
- [x] `SummaryCard` untuk wallet mode bulanan (`isMonthly = true`): `total` mengakumulasi saldo sepanjang waktu (`income - expense + transfer_in - transfer_out`), sedangkan `income` & `expense` bulan berjalan tetap murni transaksi non-transfer.

### 1.1 Database Layer (`lib/data/datasources/local/database_helper.dart`)
- [x] Naikkan konstanta `_dbVersion` dari `7` menjadi `8`.
- [x] Tambahkan pembuatan tabel `wallet_transfers` di `_createDB(...)` dan `_onUpgrade(...)` (`if (oldVersion < 8)`).
- [x] Tambahkan index (`from_wallet_id`, `to_wallet_id`, `date`).

### 1.2 Domain Layer
- [x] Buat entity `lib/domain/entities/wallet_transfer.dart` (`WalletTransfer extends Equatable`).

### 1.3 Providers & Logika Perhitungan Saldo
- [x] Buat `lib/presentation/providers/wallet_transfer_provider.dart` (`WalletTransferListNotifier`, `walletTransferListProvider`, `addTransfer`, `deleteTransfer`).
- [x] Perbarui `lib/presentation/providers/wallet_provider.dart` (`walletBalancesProvider`).
- [x] Perbarui `dashboardSummaryProvider` & tambah `walletActivityListProvider` di `lib/presentation/providers/transaction_provider.dart`.
- [x] Perbarui `fundingSourceBalancesProvider` & `fundingSourceHistoryProvider` di `lib/presentation/providers/funding_source_provider.dart`.

### 1.4 Presentation / UI Layer
- [x] Buat halaman `lib/presentation/pages/wallet_transfer_page.dart` (`WalletTransferPage`).
- [x] Integrasi di `lib/presentation/pages/dashboard_page.dart` (`endDrawer`, `RefreshIndicator`, `SummaryCard`, `Transaksi Terakhir`, dan `_importData`).
- [x] Integrasi di `lib/presentation/pages/wallet_list_page.dart` (shortcut `AppBar` + saldo tiap wallet).
- [x] Integrasi di `lib/presentation/widgets/summary_card.dart` (tombol pill shortcut `Transfer`).

### 1.5 Verifikasi Khusus Fitur 1
- [x] Verifikasi kalkulasi saldo wallet lewat unit test (`BudgetCalculator.computeSingleWalletBalance`).
- [ ] QA manual di perangkat/emulator (pindah antar wallet, pindah sumber dana, hapus transfer & hapus wallet `ON DELETE CASCADE`).

---

## Fitur 2: Transfer Anggaran Antar Kategori

Pendekatan: tabel terpisah `category_budget_transfers` berbasis periode agar `categories.budget` dasar tetap utuh dan **otomatis reset di bulan berikutnya** (untuk wallet `isMonthly = true`), tanpa mengubah saldo Wallet maupun Sumber Dana.

### 2.0 Keputusan Desain (Konfirmasi Awal)
- [x] Kategori tujuan dengan `budget == 0` boleh menerima transfer anggaran; kategori tersebut otomatis dihitung sebagai `effectiveBudget > 0` pada periode tersebut.
- [x] Transfer melebihi sisa budget asal menampilkan dialog peringatan *Over Budget* dengan opsi konfirmasi.
- [x] Kategori bertipe mingguan (`isWeekly = true`) menghitung limit mingguan dari `effectiveBudget` bulanan.

### 2.1 Database Layer (`lib/data/datasources/local/database_helper.dart`)
- [x] Tambahkan pembuatan tabel `category_budget_transfers` dan index `(wallet_id, date)` di `_createDB(...)` dan `_onUpgrade(...)`.

### 2.2 Domain Layer
- [x] Buat entity `lib/domain/entities/category_budget_transfer.dart` (`CategoryBudgetTransfer extends Equatable`).

### 2.3 Providers & Single Source of Truth (`effectiveBudget`)
- [x] Buat `lib/presentation/providers/category_budget_transfer_provider.dart` (`categoryBudgetTransferListProvider` & `effectiveCategoryBudgetsProvider`).
- [x] Buat helper kalkulasi terpusat di `lib/core/utils/budget_calculator.dart`.
- [x] Migrasikan pemakai `category.budget` ke `effectiveBudget`:
  - [x] `lib/presentation/widgets/budget_summary_widget.dart`
  - [x] `lib/presentation/pages/budget_detail_page.dart`
  - [x] `lib/presentation/pages/category_budget_detail_page.dart`
  - [x] `lib/presentation/providers/flex_budget_provider.dart`
  - [x] `lib/presentation/pages/add_transaction_page.dart`
  - [x] `lib/presentation/widgets/budget_alert_card.dart`

### 2.4 Presentation / UI Layer
- [x] Buat halaman `lib/presentation/pages/category_budget_transfer_page.dart` (`CategoryBudgetTransferPage`) lengkap dengan quick chips (`Semua Sisa`, `Sisakan...`), live preview, dan riwayat.
- [x] Integrasi tombol & indikator di `lib/presentation/pages/budget_detail_page.dart` dan `lib/presentation/pages/category_budget_detail_page.dart`.

### 2.5 Verifikasi Khusus Fitur 2
- [x] Verifikasi unit test: transfer bulan berjalan, reset otomatis bulan berikutnya, akumulasi non-bulanan, dan transfer ke kategori `budget == 0`.
- [ ] QA manual di perangkat/emulator untuk UI form & hapus riwayat transfer.

---

## Fitur 3: Penyelesaian Sisa Saldo Bulan Lalu (Carryover Settlement & Defisit Rollover)

Pendekatan: menghitung sisa saldo sebelum bulan berjalan (`carryover`) pada wallet mode bulanan (`isMonthly = true`). Jika positif, user mendapat alur **Carryover Settlement**; jika negatif (defisit), otomatis memotong **Flex Budget** bulan berjalan.

### 3.0 Keputusan Desain yang Sudah Disepakati
- [x] **Carryover Positif (`carryover > 0`):** Gunakan mekanisme **Carryover Settlement** (masuk Flex Budget, pindah ke Wallet lain, atau abaikan/parkir bulan ini).
- [x] **Carryover Negatif (`carryover < 0` / Defisit):** Otomatis langsung **memotong Flex Budget** bulan ini dan menampilkan keterangannya.

### 3.1 Database Layer (`lib/data/datasources/local/database_helper.dart`)
- [x] Tambahkan kolom `is_carryover_settlement` pada `wallet_transfers` dan tabel `carryover_settlements` di `_createDB(...)` dan `_onUpgrade(...)`.

### 3.2 Domain & Providers
- [x] Buat entity `lib/domain/entities/carryover_settlement.dart`.
- [x] Buat `lib/presentation/providers/carryover_provider.dart` (`carryoverSettlementProvider` & `walletCarryoverProvider`).
- [x] Perbarui `FlexBudgetState`, `flexBudgetCalculationProvider`, dan `flexTransferInSettingsProvider` di `lib/presentation/providers/flex_budget_provider.dart`.

### 3.3 Presentation / UI Layer
- [x] Buat `lib/presentation/widgets/carryover_settlement_banner.dart` (`CarryoverSettlementBanner`) dan pasang di `BudgetDetailPage` & `FlexBudgetDetailPage`.
- [x] Perbarui bagian **"Sumber Pemasukan Flex"** di `lib/presentation/pages/flex_budget_detail_page.dart` (checkbox carryover, indikator defisit, dan transfer masuk reguler).
- [x] Perbarui `lib/presentation/widgets/budget_summary_widget.dart` untuk menampilkan info carryover/defisit.

### 3.4 Verifikasi Khusus Fitur 3
- [x] Verifikasi unit test: surplus `+50.000` (settlement Flex & sweep ke Wallet Tabungan), defisit `-50.000`, serta transfer keluar reguler.
- [ ] QA manual di perangkat/emulator saat pergantian bulan & hapus transfer carryover.

---

## Fitur 4: Perbaikan Split Overflow, Dukungan Budget Mingguan & Safety Net Flex Budget (`AddTransactionPage`)

Pendekatan: menyelaraskan `lib/presentation/pages/add_transaction_page.dart` dengan `effectiveCategoryBudgetsProvider` (Fitur 2), `flexBudgetCalculationProvider` (Fitur 3), mode **Mingguan (`isWeekly`)**, dan **Flex Budget (`effectiveBudget == 0`)**.

### 4.0 Keputusan Desain (Konfirmasi Awal)
- [x] Sediakan pilihan metode di dialog overflow: **Pecah Transaksi** atau **Transfer Budget** (untuk sesama kategori bulanan ber-budget).
- [x] Kategori Mingguan (`isWeekly = true`) di `AddTransactionPage` mengacu pada **sisa limit minggu berjalan (Senin–Minggu)**.

### 4.1–4.4 Implementasi di `BudgetCalculator` & `AddTransactionPage`
- [x] Perbarui `BudgetCalculator` untuk menghitung limit/pengeluaran mingguan dan pengecualian nominal saat edit (`excludeTransactionId`).
- [x] Perbarui `_showCategoryPicker` (badge `/mg` untuk mingguan, trigger split untuk mingguan, bulanan, dan Flex).
- [x] Perbarui `_showOverflowCategoryDialog` (filter kategori ber-budget untuk main Flex, opsi `Pecah Transaksi` vs `Transfer Budget`).
- [x] Perbarui `_submitData()`, `_saveSplitTransactions()`, dan `_checkSafetyNet()` (cek ulang overflow jika nominal diubah belakangan + warning eksplisit `Flex Budget` & `Budget Mingguan`).

### 4.5 Verifikasi Khusus Fitur 4
- [x] Verifikasi unit test perhitungan mingguan & edit exclusion (`test/budget_calculator_test.dart`).
- [x] Widget test dibuat di `test/transfer_and_overflow_widget_test.dart` (analisis statis lolos tanpa error).
- [ ] Jalankan widget test di environment dengan `flutter_tester.exe` lengkap + QA manual di perangkat.

---

## Verifikasi Akhir Gabungan
- [x] Tambahkan `invalidate` provider baru pada `_importData()` di `DashboardPage` (tabel baru otomatis ikut ter-backup/restore karena berada di `fintrack.db`).
- [x] Jalankan `flutter analyze` pada seluruh file baru, file yang diubah, dan file test (**0 issues** pada 18 file yang dicek).
- [x] Jalankan unit test logika kalkulasi (`dart test test/budget_calculator_test.dart` — 8/8 test lulus).
- [ ] Jalankan `flutter test` penuh setelah memperbaiki cache SDK Windows (`flutter precache --windows` agar `flutter_tester.exe` tersedia).
