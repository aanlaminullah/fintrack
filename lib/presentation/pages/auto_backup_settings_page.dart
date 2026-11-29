import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/services/auto_backup_service.dart';
import '../providers/auto_backup_provider.dart';
import '../providers/category_provider.dart';
import '../providers/funding_source_provider.dart';
import '../providers/funding_source_transfer_provider.dart';
import '../providers/transaction_provider.dart';
import '../providers/wallet_provider.dart';

class AutoBackupSettingsPage extends ConsumerStatefulWidget {
  const AutoBackupSettingsPage({super.key});

  @override
  ConsumerState<AutoBackupSettingsPage> createState() =>
      _AutoBackupSettingsPageState();
}

class _AutoBackupSettingsPageState
    extends ConsumerState<AutoBackupSettingsPage>
    with WidgetsBindingObserver {
  // Tab pilihan tampilan file: 0 = Internal, 1 = SD Card
  int _selectedStorageTab = 0;
  bool _hasManageStoragePermission = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      ref.read(autoBackupProvider.notifier).loadSettings();
      _checkPermissionStatus();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionStatus();
      ref.read(autoBackupProvider.notifier).loadSettings();
    }
  }

  Future<void> _checkPermissionStatus() async {
    if (Platform.isAndroid) {
      final isGranted = await Permission.manageExternalStorage.isGranted;
      if (mounted) {
        setState(() {
          _hasManageStoragePermission = isGranted;
        });
      }
    } else {
      if (mounted) {
        setState(() {
          _hasManageStoragePermission = true;
        });
      }
    }
  }

  Future<bool> _ensureManageStoragePermission() async {
    if (!Platform.isAndroid) return true;

    final isGranted = await Permission.manageExternalStorage.isGranted;
    if (isGranted) {
      if (mounted) setState(() => _hasManageStoragePermission = true);
      return true;
    }

    if (!mounted) return false;

    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.sd_card, color: Colors.purple),
            SizedBox(width: 8),
            Expanded(child: Text('Izin Akses Kartu SD')),
          ],
        ),
        content: const Text(
          'Untuk dapat menyimpan cadangan langsung ke Micro SD Card fisik, Android memerlukan izin "Semua Akses Berkas" (All Files Access).\n\n'
          'Silakan ketuk "Buka Pengaturan" dan aktifkan izin tersebut untuk FinTrack.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nanti Saja'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.purple,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka Pengaturan'),
          ),
        ],
      ),
    );

    if (shouldOpen == true) {
      final reqStatus = await Permission.manageExternalStorage.request();
      if (!reqStatus.isGranted) {
        await openAppSettings();
      }
      final updated = await Permission.manageExternalStorage.isGranted;
      if (mounted) {
        setState(() => _hasManageStoragePermission = updated);
      }
      return updated;
    }
    return false;
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  void _showCustomDaysDialog(int currentDays) {
    int selectedDays = currentDays;
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Text(
                'Tentukan Interval Hari',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Pencadangan otomatis akan berjalan setiap:',
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filledTonal(
                        onPressed: selectedDays > 1
                            ? () {
                                setDialogState(() => selectedDays--);
                              }
                            : null,
                        icon: const Icon(Icons.remove),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text(
                          '$selectedDays Hari',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.teal,
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: selectedDays < 60
                            ? () {
                                setDialogState(() => selectedDays++);
                              }
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Pilihan rentang: 1 s/d 60 hari',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.teal,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    ref
                        .read(autoBackupProvider.notifier)
                        .setFrequency(
                          AutoBackupService.freqCustom,
                          customDays: selectedDays,
                        );
                    Navigator.pop(ctx);
                  },
                  child: const Text('Terapkan'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showCustomTrxDialog(int currentThreshold) {
    int selected = currentThreshold;
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Text(
                'Ambang Batas Transaksi',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Otomatis cadangkan data setiap penambahan:',
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filledTonal(
                        onPressed: selected > 1
                            ? () {
                                setDialogState(() => selected--);
                              }
                            : null,
                        icon: const Icon(Icons.remove),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text(
                          '$selected Transaksi',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.teal,
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: selected < 100
                            ? () {
                                setDialogState(() => selected++);
                              }
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.teal,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    ref
                        .read(autoBackupProvider.notifier)
                        .setTrxThreshold(selected);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Terapkan'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _pickSecondaryDirectory() async {
    await _ensureManageStoragePermission();

    final selectedDirectory = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Pilih Folder di SD Card / Memori Eksternal',
    );

    if (selectedDirectory != null) {
      await ref
          .read(autoBackupProvider.notifier)
          .setSecondaryDirectory(selectedDirectory);

      await _checkPermissionStatus();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Folder SD Card diatur:\n$selectedDirectory'),
          backgroundColor: Colors.teal,
        ),
      );
    }
  }

  Future<void> _confirmRestore(File backupFile) async {
    final fileName = p.basename(backupFile.path);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Restore dari Cadangan Ini?'),
        content: Text(
          'Anda akan mengembalikan data dari file:\n\n$fileName\n\n'
          'PERINGATAN: Seluruh data saat ini akan digantikan dengan data yang ada pada file cadangan ini. Lanjutkan?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Restore Data'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sedang merestore database...')),
        );

        await AutoBackupService.restoreFromBackup(backupFile);

        await ref.read(selectedWalletProvider.notifier).loadInitial();
        ref.invalidate(walletListProvider);
        ref.invalidate(categoryListProvider);
        ref.invalidate(transactionListProvider);
        ref.invalidate(dashboardSummaryProvider);
        ref.invalidate(fundingSourceListProvider);
        ref.invalidate(fundingSourceBalancesProvider);
        ref.invalidate(fundingSourceTransferListProvider);

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Data berhasil dipulihkan!'),
            backgroundColor: Colors.green,
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal restore: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _confirmDelete(File backupFile, {bool isSecondary = false}) async {
    final fileName = p.basename(backupFile.path);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Hapus File Cadangan?'),
        content: Text('Apakah Anda yakin ingin menghapus file:\n$fileName?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref
          .read(autoBackupProvider.notifier)
          .deleteBackup(backupFile, isSecondary: isSecondary);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('File cadangan dihapus.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(autoBackupProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Backup Otomatis',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Segarkan',
            onPressed: () {
              ref.read(autoBackupProvider.notifier).loadSettings();
            },
          ),
        ],
      ),
      body: state.isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              children: [
                // CARD 1: STATUS SWITCH & LAST BACKUP INFO
                Card(
                  elevation: 0,
                  color: state.isEnabled
                      ? Colors.teal.shade50
                      : Colors.grey.shade100,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: state.isEnabled
                          ? Colors.teal.shade200
                          : Colors.grey.shade300,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: state.isEnabled
                                    ? Colors.teal
                                    : Colors.grey.shade400,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.cloud_sync,
                                color: Colors.white,
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Pencadangan Otomatis',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    state.isEnabled
                                        ? 'Aktif (Data selalu aman)'
                                        : 'Nonaktif',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: state.isEnabled
                                          ? Colors.teal.shade800
                                          : Colors.grey.shade600,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: state.isEnabled,
                              activeTrackColor: Colors.teal,
                              onChanged: (val) {
                                ref
                                    .read(autoBackupProvider.notifier)
                                    .toggleEnabled(val);
                              },
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        Row(
                          children: [
                            Icon(
                              Icons.history,
                              size: 18,
                              color: Colors.grey.shade600,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Terakhir Dicadangkan: ',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade700,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                state.lastBackupDate != null
                                    ? DateFormat(
                                        'dd MMM yyyy, HH:mm',
                                        'id_ID',
                                      ).format(state.lastBackupDate!)
                                    : 'Belum pernah',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                if (state.isEnabled) ...[
                  // CARD 2: PILIHAN FREKUENSI WAKTU
                  const Text(
                    '1. Jadwal Berdasarkan Waktu',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      children: [
                        _buildFrequencyTile(
                          title: 'Harian (Setiap Hari)',
                          subtitle: 'Otomatis dicadangkan sekali setiap hari',
                          value: AutoBackupService.freqDaily,
                          groupValue: state.frequencyType,
                          onChanged: (val) {
                            ref
                                .read(autoBackupProvider.notifier)
                                .setFrequency(val!);
                          },
                        ),
                        const Divider(height: 1),
                        _buildFrequencyTile(
                          title: 'Setiap 3 Hari',
                          subtitle: 'Dicadangkan dengan selang 3 hari sekali',
                          value: AutoBackupService.freq3Days,
                          groupValue: state.frequencyType,
                          onChanged: (val) {
                            ref
                                .read(autoBackupProvider.notifier)
                                .setFrequency(val!);
                          },
                        ),
                        const Divider(height: 1),
                        _buildFrequencyTile(
                          title: 'Mingguan (Setiap 7 Hari)',
                          subtitle: 'Dicadangkan seminggu sekali',
                          value: AutoBackupService.freqWeekly,
                          groupValue: state.frequencyType,
                          onChanged: (val) {
                            ref
                                .read(autoBackupProvider.notifier)
                                .setFrequency(val!);
                          },
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: Radio<String>(
                            value: AutoBackupService.freqCustom,
                            groupValue: state.frequencyType,
                            activeColor: Colors.teal,
                            onChanged: (val) {
                              ref
                                  .read(autoBackupProvider.notifier)
                                  .setFrequency(val!);
                              _showCustomDaysDialog(state.customDays);
                            },
                          ),
                          title: const Text(
                            'Kustom Interval Hari',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            'Setiap ${state.customDays} hari sekali',
                            style: TextStyle(
                              color: state.frequencyType ==
                                      AutoBackupService.freqCustom
                                  ? Colors.teal
                                  : Colors.grey,
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.tune, color: Colors.teal),
                            onPressed: () {
                              ref
                                  .read(autoBackupProvider.notifier)
                                  .setFrequency(AutoBackupService.freqCustom);
                              _showCustomDaysDialog(state.customDays);
                            },
                          ),
                          onTap: () {
                            ref
                                .read(autoBackupProvider.notifier)
                                .setFrequency(AutoBackupService.freqCustom);
                            _showCustomDaysDialog(state.customDays);
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // CARD 3: PEMICU BERBASIS JUMLAH TRANSAKSI (HYBRID MODE)
                  const Text(
                    '2. Pemicu Aktivitas Transaksi (Mode Hybrid)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.orange.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.bolt,
                                  color: Colors.orange,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Cadangkan Tiap N Transaksi',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      'Langsung backup saat banyak transaksi dicatat',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: state.trxBackupEnabled,
                                activeTrackColor: Colors.teal,
                                onChanged: (val) {
                                  ref
                                      .read(autoBackupProvider.notifier)
                                      .toggleTrxBackup(val);
                                },
                              ),
                            ],
                          ),
                          if (state.trxBackupEnabled) ...[
                            const Divider(height: 24),
                            const Text(
                              'Pilih Ambang Batas Transaksi:',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [5, 10, 20].map((int count) {
                                final isSelected =
                                    state.trxThreshold == count;
                                return ChoiceChip(
                                  label: Text('$count Transaksi'),
                                  selected: isSelected,
                                  selectedColor: Colors.teal.shade100,
                                  onSelected: (selected) {
                                    if (selected) {
                                      ref
                                          .read(autoBackupProvider.notifier)
                                          .setTrxThreshold(count);
                                    }
                                  },
                                );
                              }).toList()
                                ..add(
                                  ChoiceChip(
                                    label: Text(
                                      ![5, 10, 20].contains(state.trxThreshold)
                                          ? '${state.trxThreshold} Transaksi'
                                          : 'Kustom...',
                                    ),
                                    selected: ![5, 10, 20]
                                        .contains(state.trxThreshold),
                                    selectedColor: Colors.teal.shade100,
                                    onSelected: (_) {
                                      _showCustomTrxDialog(
                                        state.trxThreshold,
                                      );
                                    },
                                  ),
                                ),
                            ),
                            const SizedBox(height: 14),
                            // Progress bar aktivitas
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.teal.shade50.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Colors.teal.shade100,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Aktivitas Terkini Menuju Backup:',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.teal.shade900,
                                        ),
                                      ),
                                      Text(
                                        '${state.trxCurrentCount} / ${state.trxThreshold}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.teal,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: state.trxThreshold > 0
                                          ? (state.trxCurrentCount /
                                                  state.trxThreshold)
                                              .clamp(0.0, 1.0)
                                          : 0.0,
                                      backgroundColor: Colors.teal.shade100,
                                      valueColor:
                                          const AlwaysStoppedAnimation<Color>(
                                        Colors.teal,
                                      ),
                                      minHeight: 6,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // CARD 4: PENYIMPANAN GANDA (SD CARD)
                  const Text(
                    '3. Penyimpanan Cadangan Ganda (SD Card)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.purple.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.sd_card,
                                  color: Colors.purple,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Salin ke Micro SD Card',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      'Simpan salinan ekstra di kartu memori',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: state.isSecondaryEnabled,
                                activeTrackColor: Colors.purple,
                                onChanged: (val) async {
                                  if (val) {
                                    await _ensureManageStoragePermission();
                                    await _checkPermissionStatus();
                                  }
                                  ref
                                      .read(autoBackupProvider.notifier)
                                      .toggleSecondaryBackup(val);
                                  if (val &&
                                      state.secondaryDirectoryPath.isEmpty) {
                                    _pickSecondaryDirectory();
                                  }
                                },
                              ),
                            ],
                          ),
                          if (state.isSecondaryEnabled) ...[
                            const Divider(height: 24),
                            if (Platform.isAndroid && !_hasManageStoragePermission) ...[
                              Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.amber.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Colors.amber.shade400,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.warning_amber_rounded,
                                      color: Colors.amber.shade900,
                                      size: 24,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Izin Akses Berkas Belum Aktif',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: Colors.amber.shade900,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          const Text(
                                            'Android membatasi penulisan SD Card tanpa izin Semua Berkas.',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Colors.black87,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.purple,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        textStyle: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      onPressed: () async {
                                        await _ensureManageStoragePermission();
                                        await _checkPermissionStatus();
                                      },
                                      child: const Text('Beri Izin'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            Text(
                              'Folder SD Card Terpilih:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.grey.shade700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.grey.shade300,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.folder_shared,
                                    size: 18,
                                    color: Colors.purple,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      state.secondaryDirectoryPath.isNotEmpty
                                          ? state.secondaryDirectoryPath
                                          : 'Belum ada folder SD Card dipilih',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontFamily: 'monospace',
                                        color: state.secondaryDirectoryPath
                                                .isNotEmpty
                                            ? Colors.black87
                                            : Colors.grey,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.purple,
                                  side: const BorderSide(
                                    color: Colors.purple,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(Icons.folder_open),
                                label: Text(
                                  state.secondaryDirectoryPath.isNotEmpty
                                      ? 'Ganti Folder SD Card'
                                      : 'Pilih Folder di SD Card',
                                ),
                                onPressed: _pickSecondaryDirectory,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.purple.shade50,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '🛡️ Proteksi Ganda: Jika memori HP diformat/rusak, salinan di SD Card tetap utuh.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.purple.shade900,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // CARD 5: RETENSI FILE
                  const Text(
                    '4. Kebijakan Retensi File',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Maksimal File Disimpan',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'File cadangan tertua akan dihapus otomatis',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          DropdownButton<int>(
                            value: state.maxRetainedFiles,
                            underline: const SizedBox(),
                            borderRadius: BorderRadius.circular(12),
                            items: [3, 5, 7, 10].map((int val) {
                              return DropdownMenuItem<int>(
                                value: val,
                                child: Text(
                                  '$val File',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.teal,
                                  ),
                                ),
                              );
                            }).toList(),
                            onChanged: (newVal) {
                              if (newVal != null) {
                                ref
                                    .read(autoBackupProvider.notifier)
                                    .setMaxRetainedFiles(newVal);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // TOMBOL MANUAL BACKUP
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.backup),
                    label: const Text(
                      'Cadangkan Sekarang (Backup Now)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () async {
                      if (state.isSecondaryEnabled && Platform.isAndroid) {
                        final hasPerm =
                            await Permission.manageExternalStorage.isGranted;
                        if (!hasPerm) {
                          await _ensureManageStoragePermission();
                          await _checkPermissionStatus();
                        }
                      }

                      final result = await ref
                          .read(autoBackupProvider.notifier)
                          .runManualBackup();
                      if (!context.mounted) return;

                      if (result.isFullSuccess) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Row(
                              children: [
                                const Icon(Icons.check_circle,
                                    color: Colors.white),
                                const SizedBox(width: 10),
                                Expanded(child: Text(result.summaryMessage)),
                              ],
                            ),
                            backgroundColor: Colors.green,
                          ),
                        );
                      } else if (result.primarySuccess &&
                          result.secondaryAttempted &&
                          !result.secondarySuccess) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            duration: const Duration(seconds: 6),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '⚠️ Memori Internal Berhasil, Kartu SD Gagal:',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  result.secondaryError ??
                                      'Akses ke Kartu SD ditolak oleh Android.',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                            backgroundColor: Colors.orange.shade800,
                            action: SnackBarAction(
                              label: 'Beri Izin',
                              textColor: Colors.white,
                              onPressed: () async {
                                await _ensureManageStoragePermission();
                                await _checkPermissionStatus();
                              },
                            ),
                          ),
                        );
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              result.primaryError != null
                                  ? 'Gagal backup: ${result.primaryError}'
                                  : 'Gagal membuat cadangan.',
                            ),
                            backgroundColor: Colors.red,
                          ),
                        );
                      }
                    },
                  ),
                ),

                const SizedBox(height: 28),

                // SECTION RIWAYAT FILE CADANGAN LOKAL DENGAN TAB PILIHAN
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Riwayat File Cadangan',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Maks: ${state.maxRetainedFiles} file / lokasi',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // TAB PEMILIH LOKASI TAMPILAN
                if (state.isSecondaryEnabled) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () =>
                                setState(() => _selectedStorageTab = 0),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: _selectedStorageTab == 0
                                    ? Colors.teal
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Memori Internal (${state.backupFiles.length})',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _selectedStorageTab == 0
                                      ? Colors.white
                                      : Colors.black54,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () =>
                                setState(() => _selectedStorageTab = 1),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: _selectedStorageTab == 1
                                    ? Colors.purple
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'SD Card (${state.secondaryBackupFiles.length})',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _selectedStorageTab == 1
                                      ? Colors.white
                                      : Colors.black54,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // DAFTAR FILE SESUAI TAB
                _buildFileList(
                  files: _selectedStorageTab == 0
                      ? state.backupFiles
                      : state.secondaryBackupFiles,
                  isSecondary: _selectedStorageTab == 1,
                  storageName: _selectedStorageTab == 0
                      ? 'Memori Internal'
                      : 'Micro SD Card',
                ),

                const SizedBox(height: 40),
              ],
            ),
    );
  }

  Widget _buildFileList({
    required List<File> files,
    required bool isSecondary,
    required String storageName,
  }) {
    if (files.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(28),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          children: [
            Icon(
              isSecondary ? Icons.sd_card_alert : Icons.folder_open,
              size: 44,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 10),
            Text(
              'Belum Ada Cadangan di $storageName',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isSecondary
                  ? 'File akan otomatis tercatat di sini saat backup berikutnya.'
                  : 'Klik "Cadangkan Sekarang" untuk membuat file cadangan.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      );
    }

    return Column(
      children: files.map((file) {
        final fileName = p.basename(file.path);
        final modified = file.lastModifiedSync();
        final size = file.lengthSync();
        final isAuto = fileName.contains('_auto_');

        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isSecondary
                        ? Colors.purple.withValues(alpha: 0.1)
                        : (isAuto
                            ? Colors.teal.withValues(alpha: 0.1)
                            : Colors.blue.withValues(alpha: 0.1)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    isSecondary
                        ? Icons.sd_card
                        : (isAuto ? Icons.auto_mode : Icons.save_as),
                    color: isSecondary
                        ? Colors.purple
                        : (isAuto ? Colors.teal : Colors.blue),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(modified)} • ${_formatFileSize(size)}',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.share,
                        size: 19,
                        color: Colors.blueGrey,
                      ),
                      tooltip: 'Bagikan / Kirim',
                      onPressed: () {
                        Share.shareXFiles([
                          XFile(file.path),
                        ], text: 'Backup Data FinTrack');
                      },
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.settings_backup_restore,
                        size: 20,
                        color: isSecondary ? Colors.purple : Colors.teal,
                      ),
                      tooltip: 'Pulihkan (Restore)',
                      onPressed: () => _confirmRestore(file),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: Colors.redAccent,
                      ),
                      tooltip: 'Hapus',
                      onPressed: () =>
                          _confirmDelete(file, isSecondary: isSecondary),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildFrequencyTile({
    required String title,
    required String subtitle,
    required String value,
    required String groupValue,
    required ValueChanged<String?> onChanged,
  }) {
    return ListTile(
      leading: Radio<String>(
        value: value,
        groupValue: groupValue,
        activeColor: Colors.teal,
        onChanged: onChanged,
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      onTap: () => onChanged(value),
    );
  }
}
