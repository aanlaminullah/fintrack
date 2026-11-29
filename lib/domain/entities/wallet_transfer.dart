import 'package:equatable/equatable.dart';
import 'category.dart';
import 'funding_source.dart';
import 'wallet.dart';

/// Represents a fund transfer between two wallets, optionally moving physical funding sources
/// and allocating the incoming amount in the destination wallet to Flex Budget, a category, or balance only.
class WalletTransfer extends Equatable {
  final int? id;
  final int fromWalletId;
  final int toWalletId;
  final int? fromFundingSourceId;
  final int? toFundingSourceId;
  final int amount;
  final DateTime date;
  final String? note;
  final bool isCarryoverSettlement;
  final String toBudgetMode; // 'flex' | 'category' | 'none'
  final int? toCategoryId;

  final Wallet? fromWallet;
  final Wallet? toWallet;
  final FundingSource? fromFundingSource;
  final FundingSource? toFundingSource;
  final Category? toCategory;

  const WalletTransfer({
    this.id,
    required this.fromWalletId,
    required this.toWalletId,
    this.fromFundingSourceId,
    this.toFundingSourceId,
    required this.amount,
    required this.date,
    this.note,
    this.isCarryoverSettlement = false,
    this.toBudgetMode = 'flex',
    this.toCategoryId,
    this.fromWallet,
    this.toWallet,
    this.fromFundingSource,
    this.toFundingSource,
    this.toCategory,
  });

  @override
  List<Object?> get props => [
    id,
    fromWalletId,
    toWalletId,
    fromFundingSourceId,
    toFundingSourceId,
    amount,
    date,
    note,
    isCarryoverSettlement,
    toBudgetMode,
    toCategoryId,
    fromWallet,
    toWallet,
    fromFundingSource,
    toFundingSource,
    toCategory,
  ];
}
