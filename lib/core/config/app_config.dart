abstract final class AppConfig {
  // Networking (consumed from Phase 09 onward — no network code before)

  /// Base URL for the REST API.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api.example.invalid',
  );

  /// Connection establishment timeout.
  static const Duration connectTimeout = Duration(seconds: 15);

  /// Response read timeout.
  static const Duration receiveTimeout = Duration(seconds: 20);

  // Pagination

  /// Default page size for paginated lists (orders, customers, etc.).
  static const int defaultPageSize = 20;

  // Invoicing / tax

  static const double defaultVatRate = 0.13;

  // Customers

  /// Non-cancelled orders needed for the "Regular" badge on a customer profile.
  static const int regularCustomerMinOrders = 3;

  // Receipt numbering (one sequence across branches; seed starts at RC-0001)

  static const String receiptNoPrefix = 'RC-';
  static const int receiptNoStart = 1;

  // Order numbering

  /// First order number issued when the shop has no orders yet, so the first order is `#TS-1001`.
  static const int orderNoStart = 1001;

  /// Human-facing order-number prefix (`#TS-1042`), per the design.
  static const String orderNoPrefix = '#TS-';

  // Audit

  /// Device id stamped on local `AuditLog` rows until Phase 09 registers real devices.
  static const String localDeviceId = 'local-device';

  // Feature flags

  /// Master switch for barcode scanning (real implementation lands Phase 01+).
  static const bool barcodeScanningEnabled = true;

  /// Below this screen width, secondary buttons drop their text labels.
  static const double narrowPhoneMaxWidth = 360;

  /// Worker queue: a job due within this many days (and not yet overdue) is flagged priority.
  static const int workerPriorityDueDays = 2;

  /// First day of the week for "this week" stats (Nepal: Sunday).
  static const int weekStartDay = DateTime.sunday;
}
