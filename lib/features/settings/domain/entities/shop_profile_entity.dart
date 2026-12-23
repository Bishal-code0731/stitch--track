import 'package:flutter/foundation.dart';

/// Shop identity printed on invoices, receipts and labels.
@immutable
class ShopProfileEntity {
  const ShopProfileEntity({
    required this.id,
    required this.shopName,
    required this.address,
    required this.vatNumber,
    required this.invoiceContact,
    this.logoUrl,
  });

  final String id;
  final String shopName;
  final String address;
  final String vatNumber;
  final String invoiceContact;
  final String? logoUrl;

  ShopProfileEntity copyWith({
    String? shopName,
    String? address,
    String? vatNumber,
    String? invoiceContact,
  }) => ShopProfileEntity(
    id: id,
    shopName: shopName ?? this.shopName,
    address: address ?? this.address,
    vatNumber: vatNumber ?? this.vatNumber,
    invoiceContact: invoiceContact ?? this.invoiceContact,
    logoUrl: logoUrl,
  );
}
