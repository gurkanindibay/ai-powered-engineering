import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';

/// Short plain-language hint for the selected correction kind.
Widget correctionKindHint(AccrualCorrectionKind kind) =>
    kind == AccrualCorrectionKind.splitReissue
    ? const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text(
          'Kira dönemine göre paylaştır: borç, gün sayısına göre paylara bölünür.',
          style: TextStyle(fontSize: 12),
        ),
      )
    : const SizedBox.shrink();
