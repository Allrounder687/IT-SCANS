import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../core/constants.dart';
import '../services/monetization_service.dart';

class MonetizationProvider extends ChangeNotifier {
  final MonetizationService _service;
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  bool _isLoading = true;
  bool _isStoreAvailable = false;
  bool _isPurchasePending = false;
  bool _isRefreshingProducts = false;
  int _scanCount = 0;
  bool _isPremium = false;
  bool _isAdSupported = false;
  int _purchasedScans = 0;
  String? _lastError;
  String? _lastMessage;
  List<String> _missingProductIds = const [];

  static const String premiumProductId = AppConstants.scanPackProductId;
  static const String yearlyProductId =
      AppConstants.yearlySubscriptionProductId;

  ProductDetails? _premiumProduct;
  ProductDetails? _yearlyProduct;

  bool get isLoading => _isLoading;
  bool get isStoreAvailable => _isStoreAvailable;
  bool get isPurchasePending => _isPurchasePending;
  bool get isRefreshingProducts => _isRefreshingProducts;
  int get scanCount => _scanCount;
  bool get isPremium => _isPremium;
  bool get isAdSupported => _isAdSupported;
  int get purchasedScans => _purchasedScans;
  String? get lastError => _lastError;
  String? get lastMessage => _lastMessage;
  List<String> get missingProductIds => List.unmodifiable(_missingProductIds);

  bool get canScan =>
      _isPremium ||
      _isAdSupported ||
      _scanCount < (MonetizationService.freeScanLimit + _purchasedScans);

  int get remainingFreeScans =>
      (MonetizationService.freeScanLimit + _purchasedScans) - _scanCount;

  ProductDetails? get premiumProduct => _premiumProduct;
  ProductDetails? get yearlyProduct => _yearlyProduct;

  MonetizationProvider([MonetizationService? service])
      : _service = service ?? MonetizationService() {
    unawaited(_init());
  }

  /// Clears transient error/success banner text after displaying it.
  void clearFeedback() {
    if (_lastError == null && _lastMessage == null) return;
    _lastError = null;
    _lastMessage = null;
    notifyListeners();
  }

  Future<void> _init() async {
    _scanCount = await _service.getScanCount();
    _isPremium = await _service.hasUnlockedPremium();
    _isAdSupported = await _service.isAdSupported();
    _purchasedScans = await _service.getPurchasedScans();

    if (Platform.isAndroid || Platform.isIOS) {
      _subscription = _service.purchaseStream.listen(
        (purchaseDetailsList) {
          unawaited(_listenToPurchaseUpdated(purchaseDetailsList));
        },
        onDone: () {
          unawaited(_subscription?.cancel());
        },
        onError: (Object error) {
          debugPrint('[ITSCANS_BILLING] purchaseStream error: $error');
          _isPurchasePending = false;
          _lastError = 'Billing connection error. Please try again.';
          notifyListeners();
        },
      );
    }

    await _loadProducts();
    _isLoading = false;
    notifyListeners();
  }

  Future<void> refreshProducts() async {
    if (_isRefreshingProducts) return;
    _isRefreshingProducts = true;
    _lastError = null;
    notifyListeners();
    try {
      await _loadProducts();
    } finally {
      _isRefreshingProducts = false;
      notifyListeners();
    }
  }

  Future<void> incrementScanCount() async {
    if (!_isPremium && !_isAdSupported) {
      await _service.incrementScanCount();
      _scanCount = await _service.getScanCount();
      notifyListeners();
    }
  }

  Future<void> chooseAdSupportedTier() async {
    await _service.setAdSupported(true);
    _isAdSupported = true;
    _lastError = null;
    _lastMessage = 'Ad-supported unlimited scans enabled.';
    notifyListeners();
  }

  Future<void> _loadProducts() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      _isStoreAvailable = false;
      return;
    }

    final available = await _service.isStoreAvailable();
    _isStoreAvailable = available;
    if (!available) {
      debugPrint('[ITSCANS_BILLING] Google Play Billing unavailable.');
      _premiumProduct = null;
      _yearlyProduct = null;
      _missingProductIds = const [premiumProductId, yearlyProductId];
      return;
    }

    try {
      final response = await _service.queryProducts({
        premiumProductId,
        yearlyProductId,
      });

      if (response.error != null) {
        debugPrint(
          '[ITSCANS_BILLING] queryProductDetails error: '
          '${response.error!.code} ${response.error!.message}',
        );
        _lastError = 'Could not load store plans (${response.error!.code}).';
      }

      ProductDetails? foundPremium;
      ProductDetails? foundYearly;
      for (final product in response.productDetails) {
        if (product.id == premiumProductId) {
          foundPremium = product;
        } else if (product.id == yearlyProductId) {
          foundYearly = product;
        }
      }
      _premiumProduct = foundPremium;
      _yearlyProduct = foundYearly;
      _missingProductIds = List<String>.from(response.notFoundIDs);

      if (_missingProductIds.isNotEmpty) {
        debugPrint(
          '[ITSCANS_BILLING] Products not found in Play Console: '
          '$_missingProductIds',
        );
      }
    } catch (e) {
      debugPrint('[ITSCANS_BILLING] queryProducts exception: $e');
      _lastError = 'Failed to connect to Google Play Store.';
    }
  }

  Future<bool> purchasePremium() async {
    _lastError = null;
    _lastMessage = null;
    if (_premiumProduct == null) {
      _lastError = _isStoreAvailable
          ? '400 Scan Pack is not active on Google Play yet. Tap Retry once published in Play Console.'
          : 'Google Play Store is unavailable on this device.';
      notifyListeners();
      return false;
    }

    try {
      _isPurchasePending = true;
      notifyListeners();
      final launched = await _service.buyConsumablePack(_premiumProduct!);
      if (!launched) {
        _isPurchasePending = false;
        _lastError = 'Could not start Google Play checkout.';
        notifyListeners();
      }
      return launched;
    } catch (e) {
      debugPrint('[ITSCANS_BILLING] purchasePremium failed: $e');
      _isPurchasePending = false;
      _lastError = 'Purchase failed to launch: $e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> purchaseYearly() async {
    _lastError = null;
    _lastMessage = null;
    if (_yearlyProduct == null) {
      _lastError = _isStoreAvailable
          ? '1-Year VIP subscription is not active on Google Play yet. Tap Retry once published in Play Console.'
          : 'Google Play Store is unavailable on this device.';
      notifyListeners();
      return false;
    }

    try {
      _isPurchasePending = true;
      notifyListeners();
      final launched = await _service.buySubscription(_yearlyProduct!);
      if (!launched) {
        _isPurchasePending = false;
        _lastError = 'Could not start Google Play checkout.';
        notifyListeners();
      }
      return launched;
    } catch (e) {
      debugPrint('[ITSCANS_BILLING] purchaseYearly failed: $e');
      _isPurchasePending = false;
      _lastError = 'Subscription failed to launch: $e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> redeemPromoCode(String code) async {
    final cleanCode = code.trim().toUpperCase();
    if (cleanCode == 'FREE' || cleanCode == 'SYEDS') {
      await _service.setPremiumUnlocked(true);
      await _service.setAdSupported(false);
      _isPremium = true;
      _isAdSupported = false;
      _lastError = null;
      _lastMessage = 'Promo code applied! Pro unlocked.';
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<void> restorePurchases() async {
    _lastError = null;
    _lastMessage = null;
    if (!_isStoreAvailable) {
      final available = await _service.isStoreAvailable();
      _isStoreAvailable = available;
      if (!available) {
        _lastError = 'Google Play Store is unavailable on this device.';
        notifyListeners();
        return;
      }
    }

    try {
      _isPurchasePending = true;
      notifyListeners();
      await _service.restorePurchases();
      _isPurchasePending = false;
      _lastMessage = 'Checking Google Play for past purchases...';
      notifyListeners();
    } catch (e) {
      debugPrint('[ITSCANS_BILLING] restorePurchases failed: $e');
      _isPurchasePending = false;
      _lastError = 'Could not restore purchases: $e';
      notifyListeners();
    }
  }

  Future<void> _listenToPurchaseUpdated(
    List<PurchaseDetails> purchaseDetailsList,
  ) async {
    for (final purchaseDetails in purchaseDetailsList) {
      debugPrint(
        '[ITSCANS_BILLING] update id=${purchaseDetails.productID} '
        'status=${purchaseDetails.status} '
        'purchaseID=${purchaseDetails.purchaseID}',
      );

      switch (purchaseDetails.status) {
        case PurchaseStatus.pending:
          _isPurchasePending = true;
          _lastError = null;
          _lastMessage =
              'Payment pending confirmation in Google Play. Your plan will unlock automatically once approved.';
          notifyListeners();
          break;

        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          _isPurchasePending = false;
          _lastError = null;
          final purchaseId = purchaseDetails.purchaseID ?? '';
          final alreadyProcessed =
              await _service.hasProcessedPurchase(purchaseId);

          if (purchaseDetails.productID == premiumProductId) {
            if (purchaseDetails.status == PurchaseStatus.purchased &&
                !alreadyProcessed) {
              await _service.addPurchasedScans(AppConstants.scanPackCredits);
              await _service.markPurchaseProcessed(purchaseId);
              _purchasedScans = await _service.getPurchasedScans();
              _lastMessage =
                  'Added ${AppConstants.scanPackCredits} scans to your account!';
            }
          } else if (purchaseDetails.productID == yearlyProductId) {
            await _service.setPremiumUnlocked(true);
            await _service.setAdSupported(false);
            await _service.markPurchaseProcessed(purchaseId);
            _isPremium = true;
            _isAdSupported = false;
            _lastMessage = purchaseDetails.status == PurchaseStatus.restored
                ? '1-Year VIP subscription restored!'
                : '1-Year VIP unlocked! Thank you for supporting IT SCANS.';
          }
          notifyListeners();
          break;

        case PurchaseStatus.canceled:
          _isPurchasePending = false;
          _lastError = null;
          _lastMessage = 'Purchase canceled.';
          notifyListeners();
          break;

        case PurchaseStatus.error:
          _isPurchasePending = false;
          _lastError = purchaseDetails.error?.message.isNotEmpty == true
              ? purchaseDetails.error!.message
              : 'Google Play could not complete the purchase.';
          debugPrint(
            '[ITSCANS_BILLING] purchase error code='
            '${purchaseDetails.error?.code} msg=$_lastError',
          );
          notifyListeners();
          break;
      }

      if (purchaseDetails.pendingCompletePurchase) {
        try {
          await _service.completePurchase(purchaseDetails);
        } catch (e) {
          debugPrint('[ITSCANS_BILLING] completePurchase failed: $e');
        }
      }
    }
  }

  /// Exposes purchase stream processing for deterministic unit testing.
  @visibleForTesting
  Future<void> handlePurchaseUpdatesForTest(
    List<PurchaseDetails> updates,
  ) {
    return _listenToPurchaseUpdated(updates);
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel() ?? Future<void>.value());
    super.dispose();
  }
}
