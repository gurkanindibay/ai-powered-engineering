import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';

import '../../../testing/test_id.dart';

/// Keeps accrual visible while secondary operations can be expanded on phones.
class DuesCompactHeader extends StatelessWidget {
  const DuesCompactHeader({
    super.key,
    required this.siteName,
    required this.showActions,
    required this.onToggleActions,
    required this.onAccrue,
  });

  final String siteName;
  final bool showActions;
  final VoidCallback onToggleActions;
  final VoidCallback? onAccrue;

  @override
  Widget build(BuildContext context) {
    return SpPageHeader(
      title: 'Aidat ve Tahsilat Yönetimi',
      icon: Icons.account_balance_wallet_outlined,
      subtitle: siteName,
      compactTrailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          testId(
            'btn_open_accrual_dialog',
            SizedBox(
              width: 72,
              height: kMinInteractiveDimension,
              child: Tooltip(
                message: 'Toplu Aidat Tahakkuku',
                child: FilledButton(
                  key: const Key('btn_open_accrual_dialog'),
                  onPressed: onAccrue,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.successFill,
                    foregroundColor: AppColors.onFill,
                    padding: EdgeInsets.zero,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.event_repeat, size: 18),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Tahakkuk',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: onAccrue == null ? null : AppColors.onFill,
                                ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          testId(
            'dues_compact_actions',
            SizedBox(
              width: kMinInteractiveDimension,
              height: kMinInteractiveDimension,
              child: IconButton(
                key: const Key('dues_compact_actions'),
                tooltip: showActions ? 'İşlemleri kapat' : 'İşlemler',
                onPressed: onToggleActions,
                icon: Icon(showActions ? Icons.expand_less : Icons.more_horiz),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
