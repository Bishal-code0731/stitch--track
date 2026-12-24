/// Order-domain failures.
sealed class OrderException implements Exception {
  const OrderException(this.message);
  final String message;

  @override
  String toString() => 'OrderException: $message';
}

/// No order (or order item) exists for the given id.
class OrderNotFoundException extends OrderException {
  const OrderNotFoundException(String id)
    : super('No order found for id "$id".');
}

/// An order was submitted with no line items.
class EmptyOrderException extends OrderException {
  const EmptyOrderException() : super('An order must have at least one item.');
}

class OrderAlreadyFinalException extends OrderException {
  const OrderAlreadyFinalException(String orderNo)
    : super('Order $orderNo is delivered and can no longer be changed.');
}

/// A stage transition that the lifecycle doesn't allow.
class InvalidStageTransitionException extends OrderException {
  const InvalidStageTransitionException(super.message);
}

/// Why an edit or cancellation was refused by the repository.
enum OrderEditRejection {
  /// The order is cancelled; it can no longer be edited.
  cancelled,

  /// Cancelling an order that is already cancelled.
  alreadyCancelled,

  /// Some garments were already handed over, so the order can't be cancelled.
  hasDeliveredItems,

  /// The garment's stage is past what this user's role may edit.
  itemLocked,

  /// A quantity below 1.
  invalidQuantity,

  /// Trial date falls after the delivery date.
  invalidDates,

  /// The new total would be less than what the customer already paid.
  belowPaid,
}

/// A business rule blocked an edit or cancellation (see [reason]).
class OrderEditRejectedException extends OrderException {
  const OrderEditRejectedException(this.reason)
    : super('Order change rejected by a business rule.');

  final OrderEditRejection reason;

  @override
  String toString() => 'OrderEditRejectedException: ${reason.name}';
}
