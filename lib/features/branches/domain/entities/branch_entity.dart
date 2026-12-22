import 'package:flutter/foundation.dart';

/// A shop branch, bilingual name/address (pure — no Drift import).
@immutable
class BranchEntity {
  const BranchEntity({
    required this.id,
    required this.nameEn,
    required this.nameNe,
    required this.addressEn,
    required this.addressNe,
    required this.contactPhone,
    required this.isActive,
    required this.createdAt,
  });

  final String id;
  final String nameEn;
  final String nameNe;
  final String addressEn;
  final String addressNe;
  final String contactPhone;
  final bool isActive;
  final DateTime createdAt;

  String name(String langCode) => langCode == 'ne' ? nameNe : nameEn;
  String address(String langCode) => langCode == 'ne' ? addressNe : addressEn;
}
