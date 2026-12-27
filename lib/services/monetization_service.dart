import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants.dart';

class MonetizationService {
  static const String _scanCountKey = 'itscans_scan_count';
  static const String _premiumUnlockedKey = 'itscans_premium_unlocked';
  static const String _adSupportedKey = 'is_ad_supported';
  static const String _purchasedScansKey = 'purchased_scans';
  static const String _processedPurchasesKey = 'processed_purchase_ids';
  static const int _maxProcessedPurchases = 50;

  static const int freeScanLimit = AppConstants.freeScanLimit;

  InAppPurchase get _iap => InAppPurchase.instance;

  Future<int> getScanCount() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_scanCountKey) ?? 0;
  }

  Future<void> incrementScanCount() async {
    final prefs = await SharedPreferences.getInstance();
    final currentCount = await getScanCount();
    await prefs.setInt(_scanCountKey, currentCount + 1);
  }

  Future<bool> hasUnlockedPremium() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_premiumUnlockedKey) ?? false;
  }

  Future<void> setPremiumUnlocked(bool unlocked) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_premiumUnlockedKey, unlocked);
  }

  Stream<List<PurchaseDetails>> get purchaseStream => _iap.purchaseStream;

  Future<bool> isStoreAvailable() async {
    try {
      return await _iap.isAvailable();
    } catch (e) {
      debugPrint('[ITSCANS_BILLING] isAvailable failed: $e');
      return false;
    }
  }

  Future<ProductDetailsResponse> queryProducts(Set<String> productIds) {
    return _iap.queryProductDetails(productIds);
  }

  Future<bool> isAdSupported() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_adSupportedKey) ?? false;
  }

  Future<void> setAdSupported(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_adSupportedKey, value);
  }

  Future<int> getPurchasedScans() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_purchasedScansKey) ?? 0;
  }

  Future<void> addPurchasedScans(int amount) async {
    final prefs = await SharedPreferences.getInstance();
    final current = prefs.getInt(_purchasedScansKey) ?? 0;
    await prefs.setInt(_purchasedScansKey, current + amount);
  }

  /// Returns `true` if [purchaseId] has already been granted locally,
  /// otherwise records it and returns `false` (prevents double-crediting on
  /// replayed purchase streams).
  Future<bool> hasProcessedPurchase(String purchaseId) async {
    if (purchaseId.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_processedPurchasesKey) ?? const [];
    return list.contains(purchaseId);
  }

  Future<void> markPurchaseProcessed(String purchaseId) async {
    if (purchaseId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final list = List<String>.from(
      prefs.getStringList(_processedPurchasesKey) ?? const [],
    );
    if (list.contains(purchaseId)) return;
    list.insert(0, purchaseId);
    if (list.length > _maxProcessedPurchases) {
      list.removeRange(_maxProcessedPurchases, list.length);
    }
    await prefs.setStringList(_processedPurchasesKey, list);
  }

  Future<bool> buyConsumablePack(ProductDetails productDetails) async {
    final purchaseParam = PurchaseParam(productDetails: productDetails);
    return _iap.buyConsumable(
      purchaseParam: purchaseParam,
      autoConsume: true,
    );
  }

  Future<bool> buySubscription(ProductDetails productDetails) async {
    final purchaseParam = PurchaseParam(productDetails: productDetails);
    return _iap.buyNonConsumable(purchaseParam: purchaseParam);
  }

  Future<void> completePurchase(PurchaseDetails purchaseDetails) async {
    if (purchaseDetails.pendingCompletePurchase) {
      await _iap.completePurchase(purchaseDetails);
    }
  }

  Future<void> restorePurchases() async {
    await _iap.restorePurchases();
  }
}
