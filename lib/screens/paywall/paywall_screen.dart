import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/responsive.dart';
import '../../core/theme.dart';
import '../../providers/monetization_provider.dart';

class PaywallScreen extends StatelessWidget {
  const PaywallScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final layout = AppLayout.of(context);
    return Scaffold(
      backgroundColor: appBackground,
      body: SafeArea(
        child: Consumer<MonetizationProvider>(
          builder: (context, monetization, child) {
            return CustomScrollView(
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: layout.isCompactHeight ? 14 : 24),
                      Icon(
                        Icons.workspace_premium_rounded,
                        size: layout.isCompactHeight ? 40 : 48,
                        color: appAccent,
                      ),
                      SizedBox(height: layout.isCompactHeight ? 10 : 16),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: layout.horizontalPadding,
                        ),
                        child: Text(
                          'Free Limit Reached',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.spaceGrotesk(
                            fontSize: layout.isNarrow ? 24 : 28,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      SizedBox(height: layout.tightGap),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: layout.horizontalPadding,
                        ),
                        child: Text(
                          'We are so sorry you have to see this! 🙈\nBut updating and keeping this app alive with new features is time consuming. The money is only needed to support the dev and his team to keep your favorite app alive.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: appTextMuted,
                            height: 1.4,
                          ),
                        ),
                      ),
                      SizedBox(height: layout.sectionGap),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: layout.horizontalPadding,
                        ),
                        child: Column(
                          children: [
                            _buildChoiceCard(
                              title: 'Ad-Supported',
                              subtitle: 'Unlimited scans, forever.',
                              price: 'Free',
                              icon: Icons.ads_click,
                              color: appSurface,
                              borderColor: appLine,
                              onTap: () async {
                                await monetization.chooseAdSupportedTier();
                                if (context.mounted) Navigator.pop(context);
                              },
                            ),
                            const SizedBox(height: 12),
                            _buildChoiceCard(
                              title: 'Buy 400 Scans',
                              subtitle:
                                  'More than enough for an average year! No subs.',
                              price: monetization.premiumProduct?.price ??
                                  '\$1.99',
                              icon: Icons.receipt_long,
                              color: appSurface,
                              borderColor: appLine,
                              onTap: monetization.isLoading
                                  ? null
                                  : () async {
                                      await monetization.purchasePremium();
                                    },
                            ),
                            const SizedBox(height: 12),
                            _buildChoiceCard(
                              title: '1-Year VIP',
                              subtitle:
                                  'Buy the dev team a coffee and enjoy absolute freedom. ❤️',
                              price: monetization.isHalfPrice
                                  ? '\$5.00/yr'
                                  : (monetization.yearlyProduct?.price ??
                                      '\$10.00/yr'),
                              icon: Icons.star_rounded,
                              color: appAccent.withValues(alpha: 0.1),
                              borderColor: appAccent,
                              textColor: appAccent,
                              isHighlight: true,
                              onTap: monetization.isLoading
                                  ? null
                                  : () async {
                                      await monetization.purchaseYearly();
                                      if (context.mounted &&
                                          monetization.isPremium) {
                                        Navigator.pop(context);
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
                              onPressed: () {
                                _showPromoDialog(context, monetization);
                              },
                              child: Text(
                                'Promo Code',
                                maxLines: 1,
                                softWrap: false,
                                style: GoogleFonts.inter(
                                  color: appTextMuted,
                                  fontSize: 14,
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
                                  fontSize: 14,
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: isHighlight ? 2 : 1),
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
              style: GoogleFonts.jetBrainsMono(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: textColor,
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
                        ? textColor.withValues(alpha: 0.8)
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
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: appSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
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
