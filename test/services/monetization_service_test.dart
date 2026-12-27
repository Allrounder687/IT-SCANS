import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:itscans/core/constants.dart';
import 'package:itscans/providers/monetization_provider.dart';
import 'package:itscans/services/monetization_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMonetizationService extends MonetizationService {
  final StreamController<List<PurchaseDetails>> controller =
      StreamController<List<PurchaseDetails>>.broadcast();
  final List<String> completedIds = [];
  bool storeAvailable = false;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> isStoreAvailable() async => storeAvailable;

  @override
  Future<ProductDetailsResponse> queryProducts(Set<String> productIds) async {
    return ProductDetailsResponse(
      productDetails: const [],
      notFoundIDs: productIds.toList(),
    );
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchaseDetails) async {
    completedIds.add(purchaseDetails.purchaseID ?? purchaseDetails.productID);
  }
}

PurchaseDetails _makePurchase({
  required String productId,
  required String purchaseId,
  required PurchaseStatus status,
  bool pendingComplete = true,
  IAPError? error,
}) {
  final details = PurchaseDetails(
    purchaseID: purchaseId,
    productID: productId,
    verificationData: PurchaseVerificationData(
      localVerificationData: 'local',
      serverVerificationData: 'server',
      source: 'google_play',
    ),
    transactionDate: '1700000000000',
    status: status,
  )
    ..pendingCompletePurchase = pendingComplete
    ..error = error;
  return details;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('freeScanLimit matches AppConstants.freeScanLimit (400)', () {
    expect(MonetizationService.freeScanLimit, AppConstants.freeScanLimit);
    expect(MonetizationService.freeScanLimit, 400);
  });

  test('increments scan count and persists premium/ad flags', () async {
    final service = MonetizationService();

    expect(await service.getScanCount(), 0);
    await service.incrementScanCount();
    await service.incrementScanCount();
    expect(await service.getScanCount(), 2);

    expect(await service.isAdSupported(), isFalse);
    await service.setAdSupported(true);
    expect(await service.isAdSupported(), isTrue);

    expect(await service.hasUnlockedPremium(), isFalse);
    await service.setPremiumUnlocked(true);
    expect(await service.hasUnlockedPremium(), isTrue);

    await service.addPurchasedScans(400);
    expect(await service.getPurchasedScans(), 400);
  });

  test('purchaseYearly never unlocks premium for free when product missing',
      () async {
    final fake = _FakeMonetizationService();
    final provider = MonetizationProvider(fake);
    await Future<void>.delayed(Duration.zero);

    final ok = await provider.purchaseYearly();

    expect(ok, isFalse);
    expect(provider.isPremium, isFalse);
    expect(provider.lastError, isNotNull);
    provider.dispose();
    await fake.controller.close();
  });

  test('scan_pack_400 credits once per purchaseId and completes purchase',
      () async {
    final fake = _FakeMonetizationService();
    final provider = MonetizationProvider(fake);
    await Future<void>.delayed(Duration.zero);

    final purchase = _makePurchase(
      productId: AppConstants.scanPackProductId,
      purchaseId: 'gpa.1234',
      status: PurchaseStatus.purchased,
    );

    await provider.handlePurchaseUpdatesForTest([purchase]);
    await provider.handlePurchaseUpdatesForTest([purchase]);

    expect(provider.purchasedScans, AppConstants.scanPackCredits);
    expect(fake.completedIds, contains('gpa.1234'));
    provider.dispose();
    await fake.controller.close();
  });

  test('yearly_subscription unlocks premium, disables ads, and completes',
      () async {
    final fake = _FakeMonetizationService();
    await fake.setAdSupported(true);
    final provider = MonetizationProvider(fake);
    await Future<void>.delayed(Duration.zero);

    final purchase = _makePurchase(
      productId: AppConstants.yearlySubscriptionProductId,
      purchaseId: 'gpa.sub.1',
      status: PurchaseStatus.purchased,
    );

    await provider.handlePurchaseUpdatesForTest([purchase]);

    expect(provider.isPremium, isTrue);
    expect(provider.isAdSupported, isFalse);
    expect(fake.completedIds, contains('gpa.sub.1'));
    provider.dispose();
    await fake.controller.close();
  });

  test('handles pending, canceled, and error purchase statuses cleanly',
      () async {
    final fake = _FakeMonetizationService();
    final provider = MonetizationProvider(fake);
    await Future<void>.delayed(Duration.zero);

    await provider.handlePurchaseUpdatesForTest([
      _makePurchase(
        productId: AppConstants.yearlySubscriptionProductId,
        purchaseId: 'p1',
        status: PurchaseStatus.pending,
        pendingComplete: false,
      ),
    ]);
    expect(provider.isPurchasePending, isTrue);
    expect(provider.isPremium, isFalse);

    await provider.handlePurchaseUpdatesForTest([
      _makePurchase(
        productId: AppConstants.yearlySubscriptionProductId,
        purchaseId: 'p1',
        status: PurchaseStatus.canceled,
        pendingComplete: false,
      ),
    ]);
    expect(provider.isPurchasePending, isFalse);
    expect(provider.lastMessage, 'Purchase canceled.');

    await provider.handlePurchaseUpdatesForTest([
      _makePurchase(
        productId: AppConstants.yearlySubscriptionProductId,
        purchaseId: 'p2',
        status: PurchaseStatus.error,
        pendingComplete: false,
        error: IAPError(
          source: 'google_play',
          code: 'billing_error',
          message: 'Payment declined',
        ),
      ),
    ]);
    expect(provider.isPurchasePending, isFalse);
    expect(provider.lastError, 'Payment declined');
    provider.dispose();
    await fake.controller.close();
  });
}
