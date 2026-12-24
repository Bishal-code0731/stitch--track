import '../../../../core/database/app_database.dart';
import '../../domain/entities/scanned_garment.dart';
import '../../domain/repositories/garment_scan_repository.dart';

/// Drift-backed [GarmentScanRepository].
class LocalGarmentScanRepository implements GarmentScanRepository {
  LocalGarmentScanRepository(this._db);

  final AppDatabase _db;

  @override
  Future<ScannedGarment?> findByBarcode(String code) async {
    final value = normalizeBarcode(code);
    if (value.isEmpty) return null;
    final item = await _db.orderItemDao.getByBarcode(value);
    if (item == null) return null;
    final order = await _db.orderDao.getById(item.orderId);
    if (order == null) return null;
    final customer = await _db.customerDao.getById(order.customerId);
    final template = await _db.garmentTemplateDao.getById(
      item.garmentTemplateId,
    );
    return ScannedGarment(
      orderItemId: item.id,
      orderId: order.id,
      orderNo: order.orderNo,
      barcode: item.barcode,
      garmentEn: template?.nameEn ?? item.garmentTemplateId,
      garmentNe: template?.nameNe ?? item.garmentTemplateId,
      customerName: customer?.name ?? '',
      customerPhone: customer?.phonePrimary ?? '',
      stage: item.stage,
    );
  }
}
