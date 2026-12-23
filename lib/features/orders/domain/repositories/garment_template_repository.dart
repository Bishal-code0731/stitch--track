import '../entities/garment_template_entity.dart';

abstract interface class GarmentTemplateRepository {
  /// All active garment templates, in a stable display order.
  Future<List<GarmentTemplateEntity>> getActiveTemplates();

  /// Every template incl. inactive ones (old orders may reference retired garments).
  Future<List<GarmentTemplateEntity>> getAll();

  /// A single template by id, or null.
  Future<GarmentTemplateEntity?> getById(String id);
}
