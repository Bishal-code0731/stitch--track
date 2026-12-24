import '../../../../core/database/enums.dart';

/// What the customer has paid and not been refunded: advance + balance − refunds.
double netPaid(Iterable<({PaymentType type, double amount})> payments) {
  var paisa = 0;
  for (final p in payments) {
    final v = (p.amount * 100).round();
    paisa += p.type == PaymentType.refund ? -v : v;
  }
  return paisa / 100;
}
