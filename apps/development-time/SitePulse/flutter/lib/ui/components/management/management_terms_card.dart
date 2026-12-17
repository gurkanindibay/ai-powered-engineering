import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/repositories/management_term_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import 'handover_notice.dart';
import 'management_terms_page.dart';

/// Entry to the management terms, with the daily warning when no assembly was
/// held in time (TM-10). Shown to the manager and the auditor.
class ManagementTermsCard extends StatefulWidget {
  const ManagementTermsCard({
    super.key,
    this.canManage = false,
    this.repository,
  });

  /// Whether elections and the term length can be changed here.
  final bool canManage;
  final ManagementTermRepository? repository;

  @override
  State<ManagementTermsCard> createState() => _ManagementTermsCardState();
}

class _ManagementTermsCardState extends State<ManagementTermsCard> {
  late final ManagementTermRepository? _repository;
  bool _overdue = false;
  ManagementOverview? _overview;

  @override
  void initState() {
    super.initState();
    _repository =
        widget.repository ?? RepositoryRegistry.managementTermsOrNull();
    _load();
  }

  Future<void> _load() async {
    final repository = _repository;
    if (repository == null) return;
    try {
      final overview = await repository.overview();
      if (!mounted) return;
      setState(() {
        _overdue = overview.assemblyOverdue;
        _overview = overview;
      });
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Management terms request failed',
        tag: 'Management',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _open() async {
    await AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => ManagementTermsPage(
        repository: _repository!,
        canManage: widget.canManage,
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_repository == null) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_overview != null) HandoverNotice(overview: _overview!),
        if (_overdue)
          testId(
            'management_assembly_overdue',
            const SpStatusBadge(
              key: Key('management_assembly_overdue'),
              label: AppStrings.managementAssemblyOverdue,
              tone: SpTone.warning,
            ),
          ),
        testId(
          'management_terms_open',
          TextButton(
            key: const Key('management_terms_open'),
            onPressed: _open,
            child: const Text(AppStrings.managementTermsTitle),
          ),
        ),
      ],
    );
  }
}
