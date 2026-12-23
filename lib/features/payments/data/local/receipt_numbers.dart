import '../../../../core/config/app_config.dart';
import '../../../../core/database/app_database.dart';

/// Next receipt number: `max(existing RC-####) + 1`, never below
/// `AppConfig.receiptNoStart`. Call inside the transaction that inserts the payment.
Future<String> nextReceiptNo(AppDatabase db) async {
  final pattern = RegExp(
    '^${RegExp.escape(AppConfig.receiptNoPrefix)}(\\d+)\$',
  );
  var maxNo = AppConfig.receiptNoStart - 1;
  for (final p in await db.paymentDao.getAll()) {
    final n = int.tryParse(pattern.firstMatch(p.receiptNo)?.group(1) ?? '');
    if (n != null && n > maxNo) maxNo = n;
  }
  return '${AppConfig.receiptNoPrefix}${(maxNo + 1).toString().padLeft(4, '0')}';
}
