import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/datasources/local/database_helper.dart';

class BackupResult {
  final bool primarySuccess;
  final File? primaryFile;
  final String? primaryError;
  final bool secondaryAttempted;
  final bool secondarySuccess;
  final String? secondaryError;

  const BackupResult({
    required this.primarySuccess,
    this.primaryFile,
    this.primaryError,
    this.secondaryAttempted = false,
    this.secondarySuccess = false,
    this.secondaryError,
  });

  bool get isFullSuccess =>
      primarySuccess && (!secondaryAttempted || secondarySuccess);

  String get summaryMessage {
    if (!primarySuccess) return 'Gagal backup internal: $primaryError';
    if (secondaryAttempted && !secondarySuccess) {
      return 'Backup Internal berhasil! Namun gagal ke SD Card: $secondaryError';
    }
    if (secondaryAttempted && secondarySuccess) {
      return 'Cadangan berhasil disimpan di Memori Internal & SD Card!';
    }
    return 'Cadangan baru berhasil disimpan di Memori Internal!';
  }
}

class AutoBackupService {
  // Key Pengaturan Waktu
  static const String keyEnabled = 'auto_backup_enabled';
  static const String keyFrequencyType = 'auto_backup_frequency_type';
  static const String keyCustomDays = 'auto_backup_custom_days';
  static const String keyLastBackupTime = 'auto_backup_last_time';
  static const String keyMaxRetainedFiles = 'auto_backup_max_files';
  static const String keyCustomDirectory = 'auto_backup_custom_directory';

  // Key Pengaturan Berbasis Jumlah Transaksi (Hybrid Mode)
  static const String keyTrxBackupEnabled = 'auto_backup_trx_enabled';
  static const String keyTrxThreshold = 'auto_backup_trx_threshold';
  static const String keyTrxCurrentCount = 'auto_backup_trx_current_count';

  // Key Pengaturan Penyimpanan Ganda (SD Card / Lokasi Kedua)
  static const String keySecondaryEnabled = 'auto_backup_secondary_enabled';
  static const String keySecondaryDirectory = 'auto_backup_secondary_directory';

  // Frekuensi yang didukung
  static const String freqDaily = 'daily';
  static const String freq3Days = '3_days';
  static const String freqWeekly = 'weekly';
  static const String freqCustom = 'custom';

  /// Mendapatkan folder penyimpanan backup utama (Memori Internal Dokumen/Download)
  static Future<Directory> getBackupDirectory() async {
    final prefs = await SharedPreferences.getInstance();
    final customPath = prefs.getString(keyCustomDirectory);

    if (customPath != null && customPath.isNotEmpty) {
      final dir = Directory(customPath);
      if (await dir.exists()) return dir;
    }

    if (Platform.isAndroid) {
      // 1. Coba gunakan folder Documents publik di Android
      final publicDocs =
          Directory('/storage/emulated/0/Documents/FinTrack_Backups');
      try {
        if (!await publicDocs.exists()) {
          await publicDocs.create(recursive: true);
        }
        return publicDocs;
      } catch (_) {}

      // 2. Coba folder Download publik di Android
      final publicDownload =
          Directory('/storage/emulated/0/Download/FinTrack_Backups');
      try {
        if (!await publicDownload.exists()) {
          await publicDownload.create(recursive: true);
        }
        return publicDownload;
      } catch (_) {}
    }

    // Fallback cross-platform (Windows / iOS / Android Fallback)
    final appDocDir = await getApplicationDocumentsDirectory();
    final fallbackDir = Directory(p.join(appDocDir.path, 'FinTrack_Backups'));
    if (!await fallbackDir.exists()) {
      await fallbackDir.create(recursive: true);
    }
    return fallbackDir;
  }

  /// Mendapatkan folder penyimpanan kedua (Micro SD Card atau folder eksternal lain)
  static Future<Directory?> getSecondaryDirectory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isSecondaryEnabled = prefs.getBool(keySecondaryEnabled) ?? false;
      if (!isSecondaryEnabled) return null;

      final secondaryPath = prefs.getString(keySecondaryDirectory);
      if (secondaryPath == null || secondaryPath.isEmpty) return null;

      final dir = Directory(secondaryPath);
      if (!await dir.exists()) {
        try {
          await dir.create(recursive: true);
        } catch (e) {
          throw Exception('Tidak dapat membuat folder di SD Card ($e). Periksa izin akses.');
        }
      }
      return dir;
    } catch (e) {
      rethrow;
    }
  }

  /// Mengecek apakah waktu sekarang sudah saatnya melakukan auto-backup berdasarkan kalender
  static Future<bool> isDueForBackup() async {
    final prefs = await SharedPreferences.getInstance();
    final isEnabled = prefs.getBool(keyEnabled) ?? true;
    if (!isEnabled) return false;

    final lastBackupIso = prefs.getString(keyLastBackupTime);
    if (lastBackupIso == null) return true;

    final lastBackup = DateTime.tryParse(lastBackupIso);
    if (lastBackup == null) return true;

    final freqType = prefs.getString(keyFrequencyType) ?? freqDaily;
    int requiredDays = 1;

    switch (freqType) {
      case freqDaily:
        requiredDays = 1;
        break;
      case freq3Days:
        requiredDays = 3;
        break;
      case freqWeekly:
        requiredDays = 7;
        break;
      case freqCustom:
        requiredDays = prefs.getInt(keyCustomDays) ?? 1;
        if (requiredDays < 1) requiredDays = 1;
        break;
      default:
        requiredDays = 1;
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final lastDay = DateTime(lastBackup.year, lastBackup.month, lastBackup.day);
    final diffDays = today.difference(lastDay).inDays;

    return diffDays >= requiredDays;
  }

  /// Menambah counter transaksi baru. Mengembalikan TRUE jika mencapai ambang batas (threshold).
  static Future<bool> incrementTransactionCount() async {
    final prefs = await SharedPreferences.getInstance();
    final isTrxBackupEnabled = prefs.getBool(keyTrxBackupEnabled) ?? true;
    if (!isTrxBackupEnabled) return false;

    final threshold = prefs.getInt(keyTrxThreshold) ?? 5;
    int currentCount = prefs.getInt(keyTrxCurrentCount) ?? 0;
    currentCount++;

    await prefs.setInt(keyTrxCurrentCount, currentCount);
    return currentCount >= threshold;
  }

  /// Mereset counter transaksi menjadi 0
  static Future<void> resetTransactionCount() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(keyTrxCurrentCount, 0);
  }

  /// Eksekusi proses pencadangan database (ke Memori Internal + SD Card jika aktif)
  static Future<BackupResult> executeBackup({bool isManual = false}) async {
    File? primaryTargetFile;
    String? primaryErr;
    bool secAttempted = false;
    bool secSuccess = false;
    String? secErr;

    final prefs = await SharedPreferences.getInstance();
    final maxRetained = prefs.getInt(keyMaxRetainedFiles) ?? 5;

    try {
      final dbHelper = DatabaseHelper.instance;
      final db = await dbHelper.database;

      // 1. Flush WAL dan checkpoint SQLite
      try {
        await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
      } catch (_) {}

      final dbPath = await dbHelper.getDbPath();
      final sourceFile = File(dbPath);

      if (!await sourceFile.exists()) {
        throw Exception('File database fintrack.db tidak ditemukan.');
      }

      final now = DateTime.now();
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(now);
      final prefix = isManual ? 'fintrack_manual' : 'fintrack_auto';
      final fileName = '${prefix}_$timestamp.db';

      // 2. Salin ke Folder Utama (Memori Internal)
      try {
        final primaryDir = await getBackupDirectory();
        final primaryTargetPath = p.join(primaryDir.path, fileName);
        primaryTargetFile = await sourceFile.copy(primaryTargetPath);
        await rotateBackups(maxRetained, targetDir: primaryDir);
      } catch (e) {
        primaryErr = e.toString();
      }

      // 3. Salin ke Folder Kedua (SD Card) jika diaktifkan
      final isSecondaryEnabled = prefs.getBool(keySecondaryEnabled) ?? false;
      if (isSecondaryEnabled) {
        secAttempted = true;
        try {
          final secondaryDir = await getSecondaryDirectory();
          if (secondaryDir != null) {
            final secondaryTargetPath = p.join(secondaryDir.path, fileName);
            try {
              await sourceFile.copy(secondaryTargetPath);
            } catch (_) {
              // Fallback stream copy jika File.copy mengalami kendala cross-device filesystem (FAT32/exFAT)
              final inStream = sourceFile.openRead();
              final outSink = File(secondaryTargetPath).openWrite();
              await inStream.pipe(outSink);
              await outSink.flush();
              await outSink.close();
            }
            await rotateBackups(maxRetained, targetDir: secondaryDir);
            secSuccess = true;
          } else {
            secErr = 'Folder SD Card belum dipilih atau kartu tidak terbaca.';
          }
        } catch (e) {
          final errStr = e.toString();
          if (errStr.contains('Operation not permitted') ||
              errStr.contains('Permission denied') ||
              errStr.contains('Access is denied')) {
            secErr =
                'Izin akses berkas (All Files Access) belum diaktifkan untuk FinTrack di pengaturan Android.';
          } else {
            secErr = errStr;
          }
        }
      }

      // 4. Update riwayat waktu pencadangan jika primary berhasil
      if (primaryTargetFile != null) {
        await prefs.setString(keyLastBackupTime, now.toIso8601String());
        await resetTransactionCount();
      }

      return BackupResult(
        primarySuccess: primaryTargetFile != null,
        primaryFile: primaryTargetFile,
        primaryError: primaryErr,
        secondaryAttempted: secAttempted,
        secondarySuccess: secSuccess,
        secondaryError: secErr,
      );
    } catch (e) {
      return BackupResult(
        primarySuccess: false,
        primaryError: e.toString(),
        secondaryAttempted: secAttempted,
        secondarySuccess: secSuccess,
        secondaryError: secErr,
      );
    }
  }

  /// Rotasi file: Hapus backup terlama jika jumlah melebihi maxFiles
  static Future<void> rotateBackups(int maxFiles, {Directory? targetDir}) async {
    try {
      final backups = await getExistingBackups(targetDir: targetDir);
      if (backups.length > maxFiles) {
        final toDelete = backups.sublist(maxFiles);
        for (final file in toDelete) {
          try {
            if (await file.exists()) {
              await file.delete();
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Mengambil semua file backup yang tersimpan di folder (diurutkan terbaru ke terlama)
  static Future<List<File>> getExistingBackups({Directory? targetDir}) async {
    try {
      final dir = targetDir ?? await getBackupDirectory();
      if (!await dir.exists()) return [];

      final entities = dir.listSync();
      final List<File> backupFiles = [];

      for (final entity in entities) {
        if (entity is File &&
            entity.path.endsWith('.db') &&
            p.basename(entity.path).startsWith('fintrack_')) {
          backupFiles.add(entity);
        }
      }

      backupFiles.sort((a, b) {
        try {
          final aTime = a.lastModifiedSync();
          final bTime = b.lastModifiedSync();
          return bTime.compareTo(aTime);
        } catch (_) {
          return 0;
        }
      });

      return backupFiles;
    } catch (_) {
      return [];
    }
  }

  /// Menghapus file backup tertentu
  static Future<bool> deleteBackup(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Memulihkan database dari salah satu file backup yang dipilih
  static Future<void> restoreFromBackup(File backupFile) async {
    await DatabaseHelper.instance.restoreDatabase(backupFile);
  }
}
