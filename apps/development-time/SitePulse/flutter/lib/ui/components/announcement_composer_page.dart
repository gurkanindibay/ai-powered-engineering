import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../design_system/sp_feedback.dart';
import 'app_fullscreen_page.dart';

class AnnouncementComposerPage extends StatefulWidget {
  final Future<bool> Function(String title, String body) onSubmit;

  /// Set when correcting a published announcement instead of writing one.
  final String? initialTitle;
  final String? initialBody;

  const AnnouncementComposerPage({
    super.key,
    required this.onSubmit,
    this.initialTitle,
    this.initialBody,
  });

  @override
  State<AnnouncementComposerPage> createState() =>
      _AnnouncementComposerPageState();
}

class _AnnouncementComposerPageState extends State<AnnouncementComposerPage> {
  final _formKey = GlobalKey<FormState>();
  late final _titleController = TextEditingController(
    text: widget.initialTitle,
  );
  late final _bodyController = TextEditingController(text: widget.initialBody);
  bool _isSubmitting = false;
  bool _discard = false;

  bool get _dirty =>
      _titleController.text != (widget.initialTitle ?? '') ||
      _bodyController.text != (widget.initialBody ?? '');

  /// Leaving with typed text asks first (#1875).
  Future<void> _confirmDiscard() async {
    final discard = await showSpConfirmDialog(
      context,
      title: 'Değişiklikler silinsin mi?',
      message: 'Yazdıklarınız kaydedilmedi.',
      confirmLabel: 'Sil ve çık',
      confirmKey: 'announcement_discard_confirm',
    );
    if (!discard || !mounted) return;
    setState(() => _discard = true);
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSubmitting = true);
    final created = await widget.onSubmit(
      _titleController.text,
      _bodyController.text,
    );
    if (!mounted) return;
    if (created) {
      setState(() => _discard = true);
      Navigator.pop(context);
    } else {
      setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initialTitle != null;
    final page = AppFullscreenPage(
      title: editing ? 'Duyuruyu Düzenle' : 'Site Duyurusu Yayınla',
      subtitle: 'Duyuru, bu sitedeki sakinlerin ekranında gösterilir.',
      subtitleMaxLines: 3,
      // maybePop, so the discard question below is asked.
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        tooltip: AppStrings.back,
        onPressed: () => Navigator.maybePop(context),
      ),
      icon: const Icon(Icons.campaign_outlined, color: AppColors.accentCyan),
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          SizedBox(
            width: double.infinity,
            child: testId(
              'btn_save_announcement',
              ElevatedButton.icon(
                onPressed: _isSubmitting ? null : _submit,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_outlined),
                label: Text(
                  editing ? 'Değişikliği Kaydet' : 'Duyuruyu Yayınla',
                ),
              ),
            ),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            testId(
              'announcement_title_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                controller: _titleController,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Başlık'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Başlık zorunludur.'
                    : null,
              ),
            ),
            const SizedBox(height: 16),
            testId(
              'announcement_body_field',
              TextFormField(
                textInputAction: TextInputAction.newline,
                controller: _bodyController,
                minLines: 4,
                maxLines: 8,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'Duyuru',
                  alignLabelWithHint: true,
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Duyuru metni zorunludur.'
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
    return ListenableBuilder(
      listenable: Listenable.merge([_titleController, _bodyController]),
      builder: (context, child) => PopScope(
        canPop: _discard || !_dirty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmDiscard();
        },
        child: child!,
      ),
      child: page,
    );
  }
}
