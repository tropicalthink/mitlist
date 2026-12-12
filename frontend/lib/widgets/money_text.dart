import 'package:flutter/material.dart';

import '../theme/typography.dart';

/// A money amount in [style] (a [MitlistTypography.money] style). Use this
/// rather than [Text] for money: the spaces some languages put between the
/// number and the currency are set narrow ([MitlistTypography.moneySpan]).
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.amount, {
    super.key,
    required this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  final String amount;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => Text.rich(
        MitlistTypography.moneySpan(amount, style),
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
}
