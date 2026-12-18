import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/widgets/bidi_ltr.dart';
import 'package:speedygo_customer_app/core/widgets/sg_snackbar.dart';

/// Wraps a reference in Unicode LTR isolates so it reads `SG-000123` inside
/// Arabic sentences.
String ltrReference(String reference) => '\u2066$reference\u2069';

/// Short order reference rendered left-to-right in every locale.
class OrderReferenceText extends StatelessWidget {
  const OrderReferenceText(
    this.reference, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines = 1,
  });

  final String reference;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return BidiLtr(
      child: Text(
        reference,
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// "Référence commande" label, LTR value and a copy action for order details.
class OrderReferenceCopyRow extends StatelessWidget {
  const OrderReferenceCopyRow({
    super.key,
    required this.reference,
    this.style,
    this.mainAxisAlignment = MainAxisAlignment.center,
  });

  final String reference;
  final TextStyle? style;
  final MainAxisAlignment mainAxisAlignment;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: reference));
    if (!context.mounted) {
      return;
    }
    SgSnack.info(context, message: AppStrings.orderReferenceCopied);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: mainAxisAlignment,
      children: [
        Text('${AppStrings.orderReferenceLabel} ', style: style),
        Flexible(
          child: OrderReferenceText(
            reference,
            key: const Key('order-reference-value'),
            style: style?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          key: const Key('order-reference-copy'),
          tooltip: AppStrings.orderReferenceCopy,
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          icon: const Icon(Icons.copy_rounded),
          onPressed: () => _copy(context),
        ),
      ],
    );
  }
}
