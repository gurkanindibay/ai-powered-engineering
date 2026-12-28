import 'tr_formats.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';

/// Formats a date as `yyyy-MM-dd`, the wire format of every effective date.
String formatEffectiveDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// A date as users read it, `dd.MM.yyyy`.
String formatDisplayDate(DateTime date) => trDay(formatEffectiveDate(date));

/// A read-only date field that opens a picker. The latest selectable date is
/// today: an effective date is never in the future (EPIC-08 STORY-08-10).
class SpEffectiveDateField extends StatelessWidget {
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  final String label;

  /// The latest selectable day when the server's date is known.
  final DateTime? lastDate;
  final String? errorText;

  /// How the picked day is shown; the wire format by default.
  final String Function(DateTime) format;

  const SpEffectiveDateField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'Geçerlilik Tarihi',
    this.lastDate,
    this.errorText,
    this.format = formatDisplayDate,
  });

  @override
  Widget build(BuildContext context) {
    return buttonSemantics(child: InkWell(
      onTap: () async {
        final now = DateTime.now();
        final today = lastDate ?? DateTime(now.year, now.month, now.day);
        final picked = await showDatePicker(
          context: context,
          initialDate: value.isAfter(today) ? today : value,
          firstDate: DateTime(2000),
          lastDate: today,
        );
        if (picked != null) onChanged(picked);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          errorText: errorText,
          errorMaxLines: 3,
          suffixIcon: const Icon(Icons.calendar_today, size: 18),
        ),
        child: Text(format(value)),
      ),
    ));
  }
}
