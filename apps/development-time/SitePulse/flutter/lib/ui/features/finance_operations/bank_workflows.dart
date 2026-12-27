import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/step_up_prompt.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';

import '../../../testing/test_id.dart';
import 'finance_workflow.dart';

const _feedProviders = {
  'KUVEYT_TURK': 'Kuveyt Türk',
  'STATEMENT_FILE': 'Ekstre dosyası',
  'SANDBOX': 'Test ortamı',
};

String _feedStatusLabel(String status) => switch (status) {
  'ACTIVE' => 'Etkin',
  'ERROR' => 'Hata',
  _ => 'Durum bilinmiyor',
};

String _formatSyncTime(String raw) {
  final time = DateTime.tryParse(raw);
  return time == null
      ? 'bilinmiyor'
      : DateFormat('dd.MM.yyyy HH:mm').format(time.toLocal());
}

Future<void> showBankFeeds(
  BuildContext context,
  FinanceOperationsRepository repo, {
  PaymentsRepository? paymentProfiles,
}) => showFinanceWorkflow(
  context,
  title: 'Banka akışları ve eşleştirme',
  load: repo.feeds,
  build: (context, feeds, reload) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      financeActions([
        financeAction(
          'finance_ops_new_feed',
          'Banka akışı ekle',
          () => openFinanceForm(
            context,
            reload,
            title: 'Banka akışı ekle',
            fields: const [
              FinanceField(
                'provider',
                'Sağlayıcı',
                options: _feedProviders,
              ),
              FinanceField('account_iban', 'Hesap IBAN'),
              FinanceField(
                'credential_ref',
                'Kimlik bilgisi referansı',
                optional: true,
              ),
            ],
            save: repo.createFeed,
          ),
        ),
        financeAction(
          'finance_ops_match',
          'Havale için eşleşme ara',
          () => _showSuggestions(context, repo),
        ),
        if (paymentProfiles != null)
          financeAction(
            'finance_ops_payer_names',
            'Gönderen adları',
            () => _showPayerNames(context, repo, paymentProfiles),
          ),
        financeAction(
          'finance_ops_kuveyt_status',
          'Kuveyt Türk bağlantı durumu',
          () => showFinanceWorkflow(
            context,
            title: 'Kuveyt Türk test ortamı',
            load: repo.bankStatus,
            build: (_, status, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status['client_id_configured'] == true
                      ? 'İstemci yapılandırıldı'
                      : 'İstemci yapılandırılmadı',
                ),
                Text(
                  status['private_key_present'] == true &&
                          status['public_key_present'] == true
                      ? 'Anahtarlar hazır'
                      : 'Anahtarlar eksik',
                ),
              ],
            ),
          ),
        ),
      ]),
      financeRows([
        for (final feed in feeds)
          ListTile(
            title: Text(
              _feedProviders[feed.text('provider')] ?? 'Diğer sağlayıcı',
            ),
            subtitle: Text(
              [
                feed.text('account_iban'),
                _feedStatusLabel(feed.text('status')),
                if (feed['last_synced_at'] != null)
                  'Son eşitleme: ${_formatSyncTime(feed.text('last_synced_at'))}',
                if (feed['last_error'] != null) 'Son eşitlemede hata oluştu.',
              ].join(' · '),
            ),
            trailing: financeAction(
              'finance_ops_sync_${feed.id}',
              'Eşitle',
              () => openFinanceForm(
                context,
                reload,
                title: 'Banka akışını eşitle',
                fields: const [],
                save: (_) async {
                  final result = await repo.syncFeed(feed.id);
                  if (context.mounted) {
                    SpToast.info(
                      context,
                      'Alınan hareket sayısı · ${result.text('fetched_lines')}',
                    );
                  }
                },
              ),
            ),
          ),
      ], 'Banka akışı yok'),
    ],
  ),
);

Future<void> _showPayerNames(
  BuildContext context,
  FinanceOperationsRepository repo,
  PaymentsRepository profiles,
) => showFinanceWorkflow(
  context,
  title: 'Gönderen adları',
  load: repo.units,
  build: (context, units, _) => financeRows([
    for (final unit in units)
      ListTile(
        title: Text(unit.text('label')),
        trailing: financeAction(
          'finance_ops_payer_names_${unit.text('id')}',
          'Düzenle',
          () => showFinanceWorkflow(
            context,
            title: unit.text('label'),
            load: () async =>
                (await profiles.matchingCriteria(unit.text('id')))
                    ?.registeredPayerNames ??
                <String>[],
            build: (context, names, reload) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (names.isEmpty) const Text('Kayıtlı gönderen adı yok'),
                for (final name in names) Text(name),
                financeAction(
                  'finance_ops_edit_payer_names',
                  'Gönderen adlarını düzenle',
                  () => openFinanceForm(
                    context,
                    reload,
                    title: 'Gönderen adlarını düzenle',
                    fields: [
                      FinanceField(
                        'payer_names',
                        'Gönderen adları (her satıra bir ad)',
                        kind: FinanceFieldKind.multiline,
                        optional: true,
                        initial: names.join('\n'),
                      ),
                    ],
                    save: (body) async {
                      final payerNames = body
                          .text('payer_names')
                          .split('\n')
                          .map((name) => name.trim())
                          .where((name) => name.isNotEmpty)
                          .toSet()
                          .toList();
                      final updated = await profiles.updatePayerNames(
                        unitId: unit.text('id'),
                        names: payerNames,
                      );
                      if (updated == null)
                        throw const InvalidServerResponseException();
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
  ], 'Bağımsız bölüm yok'),
);

Future<void> _showSuggestions(
  BuildContext context,
  FinanceOperationsRepository repo,
) async {
  List<FinanceRecord> candidates = [];
  final searched = await showFinanceForm(
    context,
    title: 'Havale için eşleşme ara',
    fields: const [
      FinanceField('amount', 'Havale tutarı', kind: FinanceFieldKind.money),
      FinanceField('description', 'Havale açıklaması'),
      FinanceField('sender_name', 'Gönderen adı', optional: true),
      FinanceField('reference', 'Havale referansı', optional: true),
    ],
    save: (body) async {
      final suggestions = await repo.suggest({
        'transfers': [body],
      });
      candidates = suggestions.expand((row) => row.rows('candidates')).toList();
    },
  );
  if (!searched || !context.mounted) return;
  await AppFullscreenPage.push<void>(
    context: context,
    builder: (_) => AppFullscreenPage(
      title: 'Havale eşleşmeleri',
      child: financeRows([
        for (final candidate in candidates)
          ListTile(
            title: Text(candidate.text('unit_label')),
            subtitle: Text(
              'Eşleşme puanı ${candidate.text('confidence')} / 100',
            ),
            trailing: Text(candidate.money('open_amount')),
          ),
      ], 'Havale ile eşleşen bölüm bulunamadı'),
    ),
  );
}

Future<T> _withBankStepUp<T>(
  BuildContext context,
  Future<T> Function() action,
) async {
  try {
    return await action();
  } on ApiException catch (error) {
    if (error.code != 'STEP_UP_REQUIRED' || !context.mounted) rethrow;
    final confirmed = await showStepUpPrompt(
      context,
      reason: 'Banka entegrasyonunu yönetmek için şifrenizi doğrulayın.',
    );
    if (!confirmed || !context.mounted) rethrow;
    return action();
  }
}

Future<void> showBankConfiguration(
  BuildContext context,
  FinanceOperationsRepository repo,
) => showFinanceWorkflow(
  context,
  title: 'Kuveyt Türk test ortamı',
  load: repo.bankStatus,
  build: (context, status, reload) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      testId(
        'finance_ops_bank_status',
        Text(
          status['client_id_configured'] == true
              ? 'Bağlantı durumu: yapılandırıldı'
              : 'Bağlantı durumu: yapılandırılmadı. Test etmeden önce bağlantıyı yapılandırın.',
          key: const ValueKey('finance_ops_bank_status'),
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      financeActions([
      financeAction(
        'finance_ops_configure_bank',
        'Bağlantıyı yapılandır',
        () => openFinanceForm(
          context,
          reload,
          title: 'Bağlantıyı yapılandır',
          fields: const [
            FinanceField('client_id', 'İstemci kimliği'),
            FinanceField(
              'client_secret',
              'İstemci parolası',
              kind: FinanceFieldKind.password,
            ),
          ],
          save: (body) =>
              _withBankStepUp(context, () => repo.configureBank(body)),
        ),
      ),
      financeAction(
        'finance_ops_test_bank',
        'Bağlantıyı test et',
        () => showFinanceWorkflow(
          context,
          title: 'Bağlantı testi',
          load: () => _withBankStepUp(context, repo.testBank),
          build: (_, result, retry) => Column(
            children: [
              Text(
                result['success'] == true
                    ? 'Bağlantı başarılı'
                    : 'Bağlantı başarısız',
              ),
              financeAction('finance_ops_retest_bank', 'Tekrar dene', retry),
            ],
          ),
        ),
      ),
      ]),
    ],
  ),
);
