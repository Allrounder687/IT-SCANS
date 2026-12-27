import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/responsive.dart';
import '../../core/theme.dart';
import '../../providers/monetization_provider.dart';
import '../../widgets/pressable_scale.dart';

class PaywallScreen extends StatefulWidget {
  const PaywallScreen({super.key});

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final monetization = context.read<MonetizationProvider>();
      if (monetization.premiumProduct == null ||
          monetization.yearlyProduct == null) {
        unawaited(monetization.refreshProducts());
      }
    });
  }

  void _showFeedbackSnackBar(
    BuildContext context,
    String text, {
    bool isError = false,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          text,
          style: GoogleFonts.inter(
            color: isError ? Colors.white : Colors.black,
            fontWeight: isError ? FontWeight.w500 : FontWeight.w600,
          ),
        ),
        backgroundColor: isError ? Colors.redAccent : appAccent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = AppLayout.of(context);
    return Scaffold(
      backgroundColor: appBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Consumer<MonetizationProvider>(
          builder: (context, monetization, child) {
            final storeUnavailable = !monetization.isStoreAvailable ||
                (monetization.premiumProduct == null &&
                    monetization.yearlyProduct == null);
            final title = monetization.isPremium
                ? 'IT SCANS Pro Active'
                : (monetization.remainingFreeScans <= 0
                    ? 'Free Limit Reached'
                    : 'Upgrade to IT SCANS Pro');
            final subtitle = monetization.isPremium
                ? 'You have unlimited scans and ad-free exports. Thank you for supporting IT SCANS.'
                : 'Choose ad-free access, a one-time scan pack, or keep scanning free with ads. Payments are billed securely through Google Play.';

            return CustomScrollView(
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: layout.isCompactHeight ? 6 : 12),
                      Icon(
                        monetization.isPremium
                            ? Icons.verified_rounded
                            : Icons.workspace_premium_rounded,
                        size: layout.isCompactHeight ? 40 : 48,
                        color: appAccent,
                      ),
                      SizedBox(height: layout.isCompactHeight ? 10 : 14),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: layout.horizontalPadding,
                        ),
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.spaceGrotesk(
                            fontSize: layout.isNarrow ? 23 : 27,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      SizedBox(height: layout.tightGap),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: layout.horizontalPadding,
                        ),
                        child: Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: appTextMuted,
                            height: 1.45,
                          ),
                        ),
                      ),
                      if (monetization.isPurchasePending) ...[
                        SizedBox(height: layout.sectionGap),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: layout.horizontalPadding,
                          ),
                          child: _StatusBanner(
                            icon: const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: appAccent,
                              ),
                            ),
                            message: monetization.lastMessage ??
                                'Waiting for Google Play confirmation...',
                            borderColor: appAccent.withValues(alpha: 0.45),
                          ),
                        ),
                      ] else if (monetization.lastError != null) ...[
                        SizedBox(height: layout.sectionGap),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: layout.horizontalPadding,
                          ),
                          child: _StatusBanner(
                            icon: const Icon(
                              Icons.error_outline_rounded,
                              color: Colors.redAccent,
                              size: 18,
                            ),
                            message: monetization.lastError!,
                            borderColor:
                                Colors.redAccent.withValues(alpha: 0.5),
                          ),
                        ),
                      ] else if (monetization.lastMessage != null) ...[
                        SizedBox(height: layout.sectionGap),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: layout.horizontalPadding,
                          ),
                          child: _StatusBanner(
                            icon: const Icon(
                              Icons.check_circle_outline_rounded,
                              color: appAccent,
                              size: 18,
                            ),
                            message: monetization.lastMessage!,
                            borderColor: appAccent.withValues(alpha: 0.45),
                          ),
                        ),
                      ],
                      if (!monetization.isLoading && storeUnavailable) ...[
                        SizedBox(height: layout.tightGap),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: layout.horizontalPadding,
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: appSurface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: appLine),
                            ),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Text(
                                  'Google Play plans unavailable right now.',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    color: appTextMuted,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: monetization.isRefreshingProducts
                                      ? null
                                      : () => unawaited(
                                            monetization.refreshProducts(),
                                          ),
                                  icon: monetization.isRefreshingProducts
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: appAccent,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.refresh_rounded,
                                          size: 16,
                                          color: appAccent,
                                        ),
                                  label: Text(
                                    'Retry',
                                    style: GoogleFonts.inter(
                                      color: appAccent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      SizedBox(height: layout.sectionGap),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: layout.horizontalPadding,
                        ),
                        child: Column(
                          children: [
                            _buildChoiceCard(
                              title: 'Ad-Supported',
                              subtitle: monetization.isAdSupported
                                  ? 'Currently active — unlimited scans.'
                                  : 'Unlimited scans, free forever.',
                              price: 'Free',
                              icon: Icons.ads_click,
                              color: appSurface,
                              borderColor: monetization.isAdSupported
                                  ? appAccent.withValues(alpha: 0.6)
                                  : appLine,
                              onTap: monetization.isPremium
                                  ? null
                                  : () async {
                                      await monetization
                                          .chooseAdSupportedTier();
                                      if (context.mounted) {
                                        Navigator.pop(context);
                                      }
                                    },
                            ),
                            const SizedBox(height: 12),
                            _buildChoiceCard(
                              title: 'Buy 400 Scans',
                              subtitle:
                                  'One-time Google Play purchase. No subscription.',
                              price: monetization.premiumProduct?.price ??
                                  'Unavailable',
                              icon: Icons.receipt_long,
                              color: appSurface,
                              borderColor: appLine,
                              onTap: (monetization.isLoading ||
                                      monetization.isPurchasePending)
                                  ? null
                                  : () async {
                                      final ok =
                                          await monetization.purchasePremium();
                                      if (!ok &&
                                          context.mounted &&
                                          monetization.lastError != null) {
                                        _showFeedbackSnackBar(
                                          context,
                                          monetization.lastError!,
                                          isError: true,
                                        );
                                      }
                                    },
                            ),
                            const SizedBox(height: 12),
                            _buildChoiceCard(
                              title: '1-Year VIP',
                              subtitle:
                                  'Unlimited scans, zero ads. Billed via Google Play.',
                              price: monetization.yearlyProduct?.price ??
                                  'Unavailable',
                              icon: Icons.star_rounded,
                              color: appAccent.withValues(alpha: 0.1),
                              borderColor: appAccent,
                              textColor: appAccent,
                              isHighlight: true,
                              onTap: (monetization.isLoading ||
                                      monetization.isPurchasePending ||
                                      monetization.isPremium)
                                  ? null
                                  : () async {
                                      final ok =
                                          await monetization.purchaseYearly();
                                      if (!ok &&
                                          context.mounted &&
                                          monetization.lastError != null) {
                                        _showFeedbackSnackBar(
                                          context,
                                          monetization.lastError!,
                                          isError: true,
                                        );
                                      }
                                    },
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          layout.horizontalPadding,
                          8,
                          layout.horizontalPadding,
                          12,
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: monetization.isPurchasePending
                                  ? null
                                  : () => unawaited(
                                        monetization.restorePurchases(),
                                      ),
                              child: Text(
                                'Restore',
                                maxLines: 1,
                                softWrap: false,
                                style: GoogleFonts.inter(
                                  color: appAccent,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                _showPromoDialog(context, monetization);
                              },
                              child: Text(
                                'Promo Code',
                                maxLines: 1,
                                softWrap: false,
                                style: GoogleFonts.inter(
                                  color: appTextMuted,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                if (Navigator.canPop(context)) {
                                  Navigator.pop(context);
                                }
                              },
                              child: Text(
                                'Maybe later',
                                maxLines: 1,
                                softWrap: false,
                                style: GoogleFonts.inter(
                                  color: appTextMuted,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _showPromoDialog(
    BuildContext context,
    MonetizationProvider monetization,
  ) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return _PromoCodeDialog(
            parentContext: context,
            monetization: monetization,
          );
        },
      ),
    );
  }

  Widget _buildChoiceCard({
    required String title,
    required String subtitle,
    required String price,
    required IconData icon,
    required Color color,
    required Color borderColor,
    Color textColor = Colors.white,
    bool isHighlight = false,
    VoidCallback? onTap,
  }) {
    final isUnavailable = price == 'Unavailable';
    return PressableScale(
      pressedScale: 0.975,
      haptic: onTap != null,
      onTap: onTap,
      child: AnimatedOpacity(
        duration: AppMotion.fast,
        opacity: onTap == null && !isHighlight ? 0.72 : 1.0,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: borderColor,
              width: isHighlight ? 1.6 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Builder(
            builder: (context) {
              final layout = AppLayout.of(context);
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final cardInnerWidth =
                  layout.width - (layout.horizontalPadding * 2) - 28;
              final stackPrice = textScale > 1.2 || cardInnerWidth < 290;

              final iconWidget = Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: borderColor.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: textColor, size: 22),
              );

              final priceWidget = Text(
                price,
                softWrap: false,
                maxLines: 1,
                style: monoMetaStyle(
                  fontSize: isUnavailable ? 12 : 15,
                  fontWeight: FontWeight.bold,
                  color: isUnavailable ? appTextMuted : textColor,
                ),
              );

              final textColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    softWrap: true,
                    style: GoogleFonts.spaceGrotesk(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    softWrap: true,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: isHighlight
                          ? textColor.withValues(alpha: 0.85)
                          : appTextMuted,
                    ),
                  ),
                  if (stackPrice) ...[
                    const SizedBox(height: 8),
                    priceWidget,
                  ],
                ],
              );

              return Row(
                crossAxisAlignment: stackPrice
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  iconWidget,
                  const SizedBox(width: 12),
                  Expanded(child: textColumn),
                  if (!stackPrice) ...[
                    const SizedBox(width: 8),
                    priceWidget,
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final Widget icon;
  final String message;
  final Color borderColor;

  const _StatusBanner({
    required this.icon,
    required this.message,
    required this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: appSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.inter(
                color: Colors.white,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PromoCodeDialog extends StatefulWidget {
  final BuildContext parentContext;
  final MonetizationProvider monetization;

  const _PromoCodeDialog({
    required this.parentContext,
    required this.monetization,
  });

  @override
  State<_PromoCodeDialog> createState() => _PromoCodeDialogState();
}

class _PromoCodeDialogState extends State<_PromoCodeDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _redeem() async {
    final success =
        await widget.monetization.redeemPromoCode(_controller.text);
    if (mounted) {
      Navigator.pop(context);
    }
    if (!widget.parentContext.mounted) return;
    if (success) {
      ScaffoldMessenger.of(widget.parentContext).showSnackBar(
        SnackBar(
          content: Text(
            'Promo code applied!',
            style: GoogleFonts.inter(color: Colors.black),
          ),
          backgroundColor: appAccent,
        ),
      );
      if (widget.monetization.isPremium &&
          Navigator.canPop(widget.parentContext)) {
        Navigator.pop(widget.parentContext);
      }
    } else {
      ScaffoldMessenger.of(widget.parentContext).showSnackBar(
        SnackBar(
          content: Text(
            'Invalid code.',
            style: GoogleFonts.inter(),
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: appSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: appLine),
      ),
      title: Text(
        'Redeem Code',
        style: GoogleFonts.spaceGrotesk(color: Colors.white),
      ),
      content: TextField(
        controller: _controller,
        style: const TextStyle(color: Colors.white),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => unawaited(_redeem()),
        decoration: InputDecoration(
          hintText: 'Enter promo code',
          hintStyle: TextStyle(color: appTextMuted.withValues(alpha: 0.5)),
          enabledBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: appLine),
          ),
          focusedBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: appAccent),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: GoogleFonts.inter(color: appTextMuted),
          ),
        ),
        TextButton(
          onPressed: () => unawaited(_redeem()),
          child: Text(
            'Redeem',
            style: GoogleFonts.inter(
              color: appAccent,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}
