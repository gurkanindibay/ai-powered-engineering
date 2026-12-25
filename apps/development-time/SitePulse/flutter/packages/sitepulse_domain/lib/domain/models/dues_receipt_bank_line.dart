part of 'dues_models.dart';

/// The imported bank statement line a receipt was issued from.
class ReceiptBankLineDto {
  final DateTime date;
  final Decimal amount;
  final String description;
  final String? senderName;
  final String? senderIban;

  const ReceiptBankLineDto({
    required this.date,
    required this.amount,
    required this.description,
    this.senderName,
    this.senderIban,
  });

  static ReceiptBankLineDto? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final date = DateTime.tryParse(json['date']?.toString() ?? '');
    if (date == null) return null;
    return ReceiptBankLineDto(
      date: date,
      amount: readDecimal(json, 'amount'),
      description: json['description']?.toString() ?? '',
      senderName: json['sender_name']?.toString(),
      senderIban: json['sender_iban']?.toString(),
    );
  }
}
