part of 'payment_checkout_dialog.dart';

/// The amount field, its presets and what the typed amount will settle.
extension _CheckoutAmount on _PaymentCheckoutDialogState {
  Widget _buildAmountSection() {
    final debt = widget.dues.totalAmount;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Full width, so spaceBetween has room to separate the two labels.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              runAlignment: WrapAlignment.spaceBetween,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                Text(
                  'Ödemek İstediğiniz Tutar',
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (debt > Decimal.zero)
                  Text(
                    'Mevcut Borç: ${formatTry(debt)}',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          TextFormField(
            textInputAction: TextInputAction.done,
            controller: _amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^[\d.]*,?\d{0,2}')),
            ],
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
            decoration: InputDecoration(
              labelText: 'Tutar Giriniz (₺)',
              errorText: MoneyInput.parse(_amountCtrl.text).hasSubKurusDigits
                  ? MoneyInputMessages.scale
                  : null,
              labelStyle: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
              ),
              prefixText: '₺ ',
              prefixStyle: TextStyle(
                color: AppColors.primaryText(context),
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
              suffixIcon: _amountCtrl.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Tutarı temizle',
                      icon: const Icon(SpIcons.close, size: 16),
                      onPressed: () {
                        _amountCtrl.text = '';
                      },
                    )
                  : null,
              filled: true,
              fillColor: AppColors.background(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(
                  color: AppColors.accentCyan,
                  width: 1.5,
                ),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Quick Preset Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (debt > Decimal.zero) ...[
                  _buildQuickPresetChip(
                    label: 'Borcun Tamamı (${formatTry(debt)})',
                    amount: debt,
                  ),
                  const SizedBox(width: 6),
                  _buildQuickPresetChip(
                    label: '+₺500 Avans',
                    amount: debt + Decimal.parse('500.00'),
                  ),
                  const SizedBox(width: 6),
                  _buildQuickPresetChip(
                    label: '+₺1.000 Avans',
                    amount: debt + Decimal.parse('1000.00'),
                  ),
                ] else ...[
                  _buildQuickPresetChip(
                    label: '₺500',
                    amount: Decimal.parse('500.00'),
                  ),
                  const SizedBox(width: 6),
                  _buildQuickPresetChip(
                    label: '₺1.000',
                    amount: Decimal.parse('1000.00'),
                  ),
                  const SizedBox(width: 6),
                  _buildQuickPresetChip(
                    label: '₺2.000',
                    amount: Decimal.parse('2000.00'),
                  ),
                  const SizedBox(width: 6),
                  _buildQuickPresetChip(
                    label: '₺5.000',
                    amount: Decimal.parse('5000.00'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Dynamic calculation and allocation preview
          _buildAmountImpactBanner(),
        ],
      ),
    );
  }

  Widget _buildQuickPresetChip({
    required String label,
    required Decimal amount,
  }) {
    final isSelected = _enteredAmount == amount;
    return selectableSemantics(
      selected: isSelected,
      child: InkWell(
        onTap: () {
          _amountCtrl.text = MoneyFormatter.formatPlain(amount);
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.accentCyan.withValues(alpha: 0.15)
                : AppColors.background(context),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected
                  ? AppColors.accentCyan
                  : AppColors.border(context),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: isSelected
                  ? AppColors.primaryText(context)
                  : AppColors.textSecondary(context),
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAmountImpactBanner() {
    final debt = widget.dues.totalAmount;
    if (_enteredAmount <= Decimal.zero) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.accentRed.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              size: 16,
              color: AppColors.accentRed,
            ),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                'Lütfen geçerli bir ödeme tutarı giriniz.',
                style: TextStyle(
                  color: AppColors.dangerText(context),
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (debt > Decimal.zero) {
      if (_enteredAmount < debt) {
        final remaining = debt - _enteredAmount;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.orange.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(SpIcons.info, size: 16, color: Colors.orange),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Kısmi Ödeme: ${formatTry(_enteredAmount)} borçtan düşülecek • Kalan borç: ${formatTry(remaining)}',
                  style: const TextStyle(
                    color: Colors.orange,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      } else if (_enteredAmount == debt) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.accentGreen.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: AppColors.accentGreen.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.check_circle_outline,
                size: 16,
                color: AppColors.accentGreen,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Mevcut aidat borcunuzun tamamı kapatılacak.',
                  style: TextStyle(
                    color: AppColors.successText(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      } else {
        final surplus = _enteredAmount - debt;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.accentCyan.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: AppColors.accentCyan.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.stars_rounded,
                size: 16,
                color: AppColors.accentCyan,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${formatTry(debt)} borç kapatılacak • ${formatTry(surplus)} avans bakiyenize (Avans Bakiye) aktarılacak.',
                  style: TextStyle(
                    color: AppColors.primaryText(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.accentGreen.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: AppColors.accentGreen.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.account_balance_wallet_outlined,
              size: 16,
              color: AppColors.accentGreen,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Borcunuz bulunmuyor. ${formatTry(_enteredAmount)} tutarının tamamı avans bakiyenize (Avans Bakiye) aktarılacak.',
                style: TextStyle(
                  color: AppColors.successText(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }
  }
}
