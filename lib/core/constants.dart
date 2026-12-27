/// See docs/PRODUCT.md and docs/DECISIONS.md for the reasoning behind these
/// numbers before changing them.
class AppConstants {
  AppConstants._();

  static const int freeScanLimit = 400;

  /// Legacy lifetime unlock ID retained for reference only.
  static const String unlockProductId = 'itscans_unlock_lifetime';

  /// Active Google Play Console consumable in-app product ID (400 extra scans).
  static const String scanPackProductId = 'scan_pack_400';

  /// Active Google Play Console subscription product ID (1-Year VIP / Pro).
  static const String yearlySubscriptionProductId = 'yearly_subscription';

  /// Number of extra scans granted per [scanPackProductId] purchase.
  static const int scanPackCredits = 400;
}
