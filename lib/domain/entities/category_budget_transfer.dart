import 'package:equatable/equatable.dart';
import 'category.dart';

/// Represents a period-scoped budget reallocation between two expense categories in the same wallet.
class CategoryBudgetTransfer extends Equatable {
  final int? id;
  final int walletId;
  final int fromCategoryId;
  final int toCategoryId;
  final int amount;
  final DateTime date;
  final String? note;

  final Category? fromCategory;
  final Category? toCategory;

  const CategoryBudgetTransfer({
    this.id,
    required this.walletId,
    required this.fromCategoryId,
    required this.toCategoryId,
    required this.amount,
    required this.date,
    this.note,
    this.fromCategory,
    this.toCategory,
  });

  @override
  List<Object?> get props => [
    id,
    walletId,
    fromCategoryId,
    toCategoryId,
    amount,
    date,
    note,
    fromCategory,
    toCategory,
  ];
}
