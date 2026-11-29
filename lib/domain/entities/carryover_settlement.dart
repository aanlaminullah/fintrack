import 'package:equatable/equatable.dart';

/// Tracks how a monthly wallet's prior-month surplus was settled ('flex' | 'transfer' | 'parked').
class CarryoverSettlement extends Equatable {
  final int? id;
  final int walletId;
  final int year;
  final int month;
  final String action; // 'flex' | 'transfer' | 'parked'
  final int amount;
  final int? walletTransferId;
  final DateTime createdAt;

  const CarryoverSettlement({
    this.id,
    required this.walletId,
    required this.year,
    required this.month,
    required this.action,
    required this.amount,
    this.walletTransferId,
    required this.createdAt,
  });

  @override
  List<Object?> get props => [
    id,
    walletId,
    year,
    month,
    action,
    amount,
    walletTransferId,
    createdAt,
  ];
}
