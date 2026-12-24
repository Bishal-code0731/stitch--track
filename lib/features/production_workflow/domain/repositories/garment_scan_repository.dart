import '../entities/scanned_garment.dart';

abstract interface class GarmentScanRepository {
  /// Resolves a scanned or typed code (see [normalizeBarcode]); null if unknown.
  Future<ScannedGarment?> findByBarcode(String code);
}
