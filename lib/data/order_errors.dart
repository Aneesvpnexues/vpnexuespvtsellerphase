/// The buyer's 4-digit completion code did not match the order.
///
/// Kept separate from [PickupVerificationException] so the pickup screen can
/// show the design's "Incorrect code. Try again." message instead of a
/// connectivity error.
class InvalidCompletionCodeException implements Exception {
  const InvalidCompletionCodeException();

  @override
  String toString() => 'InvalidCompletionCodeException';
}

/// The code could not be checked — offline, the RPC is missing, the order is
/// gone, or the backend rejected the write for another reason.
///
/// [message] is short enough for the pickup screen's error line.
class PickupVerificationException implements Exception {
  const PickupVerificationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A status PATCH matched no row because the server had already moved on.
///
/// Used by [SupabaseOrderApi.updateOrderStatus] when it sends an
/// `expectedStatus` guard: a delayed "accept" must never downgrade an order
/// the pickup RPC has already confirmed.
class StaleOrderStatusException implements Exception {
  const StaleOrderStatusException();

  @override
  String toString() => 'StaleOrderStatusException';
}
