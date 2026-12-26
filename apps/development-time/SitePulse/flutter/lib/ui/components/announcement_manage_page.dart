import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

import '../../l10n/app_strings.dart';
import '../design_system/sp_feedback.dart';
import '../payments/widgets/finance_hub_widgets.dart';
import 'announcement_composer_page.dart';
import 'app_fullscreen_page.dart';

/// The manager's published announcements, with edit and withdraw.
class AnnouncementManagePage extends StatefulWidget {
  const AnnouncementManagePage({super.key, required this.siteId});

  final String siteId;

  @override
  State<AnnouncementManagePage> createState() => _AnnouncementManagePageState();
}

class _AnnouncementManagePageState extends State<AnnouncementManagePage> {
  final _repo = RepositoryRegistry.financeOperations();
  late Future<List<FinanceRecord>> _items = _load();

  Future<List<FinanceRecord>> _load() async =>
      _repo.announcements(widget.siteId);

  void _reload() => setState(() {
    _items = _load();
  });

  Future<bool> _change(Future<void> Function() action, String success) async {
    try {
      await action();
      if (!mounted) return true;
      SpToast.success(context, success);
      _reload();
      return true;
    } catch (e) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(e));
      return false;
    }
  }

  void _edit(FinanceRecord item) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AnnouncementComposerPage(
          initialTitle: item['title']?.toString() ?? '',
          initialBody: item['body']?.toString() ?? '',
          onSubmit: (title, body) => _change(
            () => _repo.updateAnnouncement(item['id'] as int, {
              'site_id': widget.siteId,
              'title': title,
              'body': body,
            }),
            'Duyuru güncellendi.',
          ),
        ),
      ),
    );
  }

  Future<void> _withdraw(FinanceRecord item) async {
    final confirmed = await showSpConfirmDialog(
      context,
      title: 'Duyuru geri çekilsin mi?',
      message:
          '"${item['title']}" sakinlerin ekranından kaldırılır. '
          'Daha önce gönderilmiş bildirimler geri alınamaz.',
      confirmLabel: 'Geri çek',
      confirmKey: 'announcement_withdraw_confirm',
    );
    if (!confirmed || !mounted) return;
    await _change(
      () => _repo.withdrawAnnouncement(item['id'] as int, widget.siteId),
      'Duyuru geri çekildi.',
    );
  }

  Widget _note(String text) => Text(
    text,
    style: TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: SpFontSize.body,
    ),
  );

  Widget _row(FinanceRecord item) {
    final created = DateTime.tryParse(item['created_at']?.toString() ?? '');
    final edited = DateTime.tryParse(item['edited_at']?.toString() ?? '');
    return FinanceHubRow(
      id: 'announcement_${item['id']}',
      title: item['title']?.toString() ?? '',
      subtitle: [
        item['body']?.toString() ?? '',
        if (created != null)
          DateFormat('dd.MM.yyyy HH:mm').format(created.toLocal()),
        if (edited != null)
          'Düzenlendi ${DateFormat('dd.MM.yyyy HH:mm').format(edited.toLocal())}',
      ].join(' · '),
      actions: [
        FinanceHubAction(
          'announcement_edit_${item['id']}',
          'Düzenle',
          () => _edit(item),
        ),
        FinanceHubAction(
          'announcement_withdraw_${item['id']}',
          'Geri çek',
          () => _withdraw(item),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Yayınlanan Duyurular',
    subtitle: 'Sakinlerin gördüğü duyurular.',
    icon: const Icon(Icons.campaign_outlined, color: AppColors.accentCyan),
    child: FutureBuilder<List<FinanceRecord>>(
      future: _items,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        final items = snap.data;
        if (items == null) return _note('Duyurular alınamadı.');
        if (items.isEmpty) return _note('Yayında duyuru yok.');
        return Column(children: [for (final item in items) _row(item)]);
      },
    ),
  );
}
