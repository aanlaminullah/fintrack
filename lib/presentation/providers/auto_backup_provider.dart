import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/auto_backup_service.dart';

class AutoBackupSettingsState {
  final bool isEnabled;
  final String frequencyType;
  final int customDays;
  final int maxRetainedFiles;
  final DateTime? lastBackupDate;
  final List<File> backupFiles;
  final String backupDirectoryPath;

  // Fitur Hybrid: Pemicu Jumlah Transaksi
  final bool trxBackupEnabled;
  final int trxThreshold;
  final int trxCurrentCount;

  // Fitur Penyimpanan Ganda: SD Card
  final bool isSecondaryEnabled;
  final String secondaryDirectoryPath;
  final List<File> secondaryBackupFiles;

  final bool isLoading;
  final String? statusMessage;

  const AutoBackupSettingsState({
    this.isEnabled = true,
    this.frequencyType = AutoBackupService.freqDaily,
    this.customDays = 1,
    this.maxRetainedFiles = 5,
    this.lastBackupDate,
    this.backupFiles = const [],
    this.backupDirectoryPath = '',
    this.trxBackupEnabled = true,
    this.trxThreshold = 5,
    this.trxCurrentCount = 0,
    this.isSecondaryEnabled = false,
    this.secondaryDirectoryPath = '',
    this.secondaryBackupFiles = const [],
    this.isLoading = false,
    this.statusMessage,
  });

  AutoBackupSettingsState copyWith({
    bool? isEnabled,
    String? frequencyType,
    int? customDays,
    int? maxRetainedFiles,
    DateTime? lastBackupDate,
    List<File>? backupFiles,
    String? backupDirectoryPath,
    bool? trxBackupEnabled,
    int? trxThreshold,
    int? trxCurrentCount,
    bool? isSecondaryEnabled,
    String? secondaryDirectoryPath,
    List<File>? secondaryBackupFiles,
    bool? isLoading,
    String? statusMessage,
  }) {
    return AutoBackupSettingsState(
      isEnabled: isEnabled ?? this.isEnabled,
      frequencyType: frequencyType ?? this.frequencyType,
      customDays: customDays ?? this.customDays,
      maxRetainedFiles: maxRetainedFiles ?? this.maxRetainedFiles,
      lastBackupDate: lastBackupDate ?? this.lastBackupDate,
      backupFiles: backupFiles ?? this.backupFiles,
      backupDirectoryPath: backupDirectoryPath ?? this.backupDirectoryPath,
      trxBackupEnabled: trxBackupEnabled ?? this.trxBackupEnabled,
      trxThreshold: trxThreshold ?? this.trxThreshold,
      trxCurrentCount: trxCurrentCount ?? this.trxCurrentCount,
      isSecondaryEnabled: isSecondaryEnabled ?? this.isSecondaryEnabled,
      secondaryDirectoryPath:
          secondaryDirectoryPath ?? this.secondaryDirectoryPath,
      secondaryBackupFiles: secondaryBackupFiles ?? this.secondaryBackupFiles,
      isLoading: isLoading ?? this.isLoading,
      statusMessage: statusMessage,
    );
  }
}

class AutoBackupNotifier extends Notifier<AutoBackupSettingsState> {
  @override
  AutoBackupSettingsState build() {
    Future.microtask(() => loadSettings());
    return const AutoBackupSettingsState(isLoading: true);
  }

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final isEnabled = prefs.getBool(AutoBackupService.keyEnabled) ?? true;
    final freqType =
        prefs.getString(AutoBackupService.keyFrequencyType) ??
        AutoBackupService.freqDaily;
    final customDays = prefs.getInt(AutoBackupService.keyCustomDays) ?? 1;
    final maxFiles = prefs.getInt(AutoBackupService.keyMaxRetainedFiles) ?? 5;

    final lastBackupIso = prefs.getString(AutoBackupService.keyLastBackupTime);
    final lastBackupDate =
        lastBackupIso != null ? DateTime.tryParse(lastBackupIso) : null;

    final backupDir = await AutoBackupService.getBackupDirectory();
    final primaryFiles = await AutoBackupService.getExistingBackups();

    // Pemicu Transaksi
    final trxEnabled =
        prefs.getBool(AutoBackupService.keyTrxBackupEnabled) ?? true;
    final trxThreshold =
        prefs.getInt(AutoBackupService.keyTrxThreshold) ?? 5;
    final trxCurrent =
        prefs.getInt(AutoBackupService.keyTrxCurrentCount) ?? 0;

    // Penyimpanan Ganda (SD Card)
    final secEnabled =
        prefs.getBool(AutoBackupService.keySecondaryEnabled) ?? false;
    final secPath =
        prefs.getString(AutoBackupService.keySecondaryDirectory) ?? '';

    List<File> secFiles = [];
    if (secEnabled && secPath.isNotEmpty) {
      final secDir = Directory(secPath);
      if (await secDir.exists()) {
        secFiles = await AutoBackupService.getExistingBackups(targetDir: secDir);
      }
    }

    state = state.copyWith(
      isEnabled: isEnabled,
      frequencyType: freqType,
      customDays: customDays,
      maxRetainedFiles: maxFiles,
      lastBackupDate: lastBackupDate,
      backupFiles: primaryFiles,
      backupDirectoryPath: backupDir.path,
      trxBackupEnabled: trxEnabled,
      trxThreshold: trxThreshold,
      trxCurrentCount: trxCurrent,
      isSecondaryEnabled: secEnabled,
      secondaryDirectoryPath: secPath,
      secondaryBackupFiles: secFiles,
      isLoading: false,
    );
  }

  Future<void> toggleEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AutoBackupService.keyEnabled, value);
    state = state.copyWith(isEnabled: value);
  }

  Future<void> setFrequency(String type, {int? customDays}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AutoBackupService.keyFrequencyType, type);
    int newCustomDays = state.customDays;
    if (customDays != null) {
      newCustomDays = customDays;
      await prefs.setInt(AutoBackupService.keyCustomDays, newCustomDays);
    }
    state = state.copyWith(frequencyType: type, customDays: newCustomDays);
  }

  Future<void> setMaxRetainedFiles(int count) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(AutoBackupService.keyMaxRetainedFiles, count);
    state = state.copyWith(maxRetainedFiles: count);
    await AutoBackupService.rotateBackups(count);
    final updatedFiles = await AutoBackupService.getExistingBackups();
    state = state.copyWith(backupFiles: updatedFiles);
  }

  // --- KONTROL PEMICU TRANSAKSI ---

  Future<void> toggleTrxBackup(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AutoBackupService.keyTrxBackupEnabled, value);
    state = state.copyWith(trxBackupEnabled: value);
  }

  Future<void> setTrxThreshold(int threshold) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(AutoBackupService.keyTrxThreshold, threshold);
    state = state.copyWith(trxThreshold: threshold);
  }

  /// Dipanggil setiap kali transaksi baru dicatat / diubah
  Future<void> recordTransactionActivity() async {
    final triggered = await AutoBackupService.incrementTransactionCount();
    if (triggered) {
      // Jalankan backup otomatis karena kuota transaksi tercapai
      await AutoBackupService.executeBackup(isManual: false);
      await loadSettings();
    } else {
      final prefs = await SharedPreferences.getInstance();
      final current =
          prefs.getInt(AutoBackupService.keyTrxCurrentCount) ?? 0;
      state = state.copyWith(trxCurrentCount: current);
    }
  }

  // --- KONTROL PENYIMPANAN GANDA (SD CARD) ---

  Future<void> toggleSecondaryBackup(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AutoBackupService.keySecondaryEnabled, value);
    state = state.copyWith(isSecondaryEnabled: value);
    if (value && state.secondaryDirectoryPath.isNotEmpty) {
      await refreshSecondaryBackups();
    }
  }

  Future<void> setSecondaryDirectory(String path) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AutoBackupService.keySecondaryDirectory, path);
    await prefs.setBool(AutoBackupService.keySecondaryEnabled, true);
    state = state.copyWith(
      secondaryDirectoryPath: path,
      isSecondaryEnabled: true,
    );
    await refreshSecondaryBackups();
  }

  Future<void> refreshSecondaryBackups() async {
    if (state.secondaryDirectoryPath.isNotEmpty) {
      final secDir = Directory(state.secondaryDirectoryPath);
      if (await secDir.exists()) {
        final files =
            await AutoBackupService.getExistingBackups(targetDir: secDir);
        state = state.copyWith(secondaryBackupFiles: files);
      }
    }
  }

  // --- MANUAL & STARTUP TRIGGER ---

  Future<BackupResult> runManualBackup() async {
    state = state.copyWith(isLoading: true);
    final result = await AutoBackupService.executeBackup(isManual: true);
    await loadSettings();
    return result;
  }

  Future<void> deleteBackup(File file, {bool isSecondary = false}) async {
    await AutoBackupService.deleteBackup(file);
    if (isSecondary) {
      await refreshSecondaryBackups();
    } else {
      final files = await AutoBackupService.getExistingBackups();
      state = state.copyWith(backupFiles: files);
    }
  }

  Future<void> checkAndTriggerAutoBackup() async {
    final isDue = await AutoBackupService.isDueForBackup();
    if (isDue) {
      final result = await AutoBackupService.executeBackup(isManual: false);
      if (result.primarySuccess) {
        await loadSettings();
      }
    }
  }
}

final autoBackupProvider =
    NotifierProvider<AutoBackupNotifier, AutoBackupSettingsState>(
      () => AutoBackupNotifier(),
    );
