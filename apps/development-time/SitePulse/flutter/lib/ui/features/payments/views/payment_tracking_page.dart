import '../../../../l10n/reminder_strings.dart';
import '../../../../testing/test_id.dart';
import '../../../payments/unit_balances.dart';

import 'package:flutter/material.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../payments/unit_balances.dart';
import '../../../../l10n/app_strings.dart';

import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../dashboard/dashboard_controller.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse/ui/design_system/sp_error_state.dart';

import '../../../components/app_fullscreen_page.dart';
import '../../../components/sp_effective_date_field.dart';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';

import '../../reconciliation/views/bank_statement_reconciliation_page.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';

import '../../../components/sp_dialog_pages.dart';
import '../../../components/dues/batch_reminder_runner.dart';

import 'package:sitepulse_domain/domain/models/auth_models.dart';

import '../../../payments/receipt_actions.dart';
import '../../../payments/payment_reassignment_page.dart';
import '../../../payments/advance_exit_settlement_queue.dart';
import '../../../payments/seller_pays_override_queue.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';

import '../../../components/tr_formats.dart';
import '../closed_month_notice.dart';

import '../widgets/manual_payment_preview_panel.dart';

part 'payment_tracking_page_content.dart';
part 'manual_collection_debts.dart';
part 'payment_tracking_actions.dart';
part 'payment_manual_date_shortcuts.dart';
part 'payment_manual_virman_flow.dart';
part 'payment_tracking_receipt_actions.dart';
part '../widgets/payment_stream_widget.dart';
part '../widgets/debt_aging_widget.dart';
