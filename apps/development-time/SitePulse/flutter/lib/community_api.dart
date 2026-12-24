import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// Server calls for resident community flows: the announcements feed and
/// issue / maintenance reports (STORY-01-04). Nothing is fabricated here.
class CommunityApi {
  CommunityApi._();

  /// Real announcements of the unit's site, or `null` when the call failed.
  static Future<({List<SiteAnnouncement> items, int count})?> fetchAnnouncements(
    String unitId,
  ) async {
    try {
      final response = await ApiClient.get(
        ApiClient.uri('/api/v1/residents/$unitId/announcements'),
      ).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final data =
          json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final items = (data['items'] as List<dynamic>? ?? const [])
          .map((e) => SiteAnnouncement.fromJson(e as Map<String, dynamic>))
          .toList();
      return (items: items, count: (data['count'] as num?)?.toInt() ?? items.length);
    } catch (_) {
      return null;
    }
  }

  /// Files a report; returns the server-issued reference (e.g. `TLP-12`) or an error.
  static Future<({String? reference, String? error})> submitIssueReport({
    required String unitId,
    required String category,
    required String description,
    required String Function(http.Response) errorMessage,
  }) async {
    final text = description.trim();
    if (text.length < 5) {
      return (reference: null, error: 'Açıklama en az 5 karakter olmalıdır.');
    }
    if (unitId.isEmpty) {
      return (reference: null, error: 'Talep için bir daire seçili olmalıdır.');
    }
    try {
      final response = await ApiClient.post(
        ApiClient.uri('/api/v1/residents/$unitId/issue-reports'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'category': category, 'description': text}),
      ).timeout(const Duration(seconds: 8));
      if (response.statusCode != 201) {
        return (reference: null, error: errorMessage(response));
      }
      final data =
          json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      return (reference: data['reference']?.toString(), error: null);
    } catch (_) {
      return (
        reference: null,
        error: 'Talebiniz iletilemedi. Bağlantınızı kontrol edip tekrar deneyin.',
      );
    }
  }

  /// The reports of one flat, or of the whole site when [unitId] is null.
  /// Returns null when they could not be read.
  static Future<List<IssueReportItem>?> fetchIssueReports({String? unitId}) async {
    try {
      final response = await ApiClient.get(
        ApiClient.uri(
          unitId == null
              ? '/api/v1/resident-requests/issue-reports'
              : '/api/v1/residents/$unitId/issue-reports',
        ),
      ).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final data = json.decode(utf8.decode(response.bodyBytes)) as List<dynamic>;
      return data
          .map((e) => IssueReportItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return null;
    }
  }
}

/// One fault report or request a resident filed.
class IssueReportItem {
  const IssueReportItem({
    required this.id,
    required this.unitLabel,
    required this.category,
    required this.description,
    required this.createdAt,
  });

  final String id;

  /// Named only in the site-wide list.
  final String unitLabel;
  final String category;
  final String description;
  final DateTime? createdAt;

  factory IssueReportItem.fromJson(Map<String, dynamic> j) => IssueReportItem(
    id: j['id']?.toString() ?? '',
    unitLabel: j['unit_label']?.toString() ?? '',
    category: j['category']?.toString() ?? '',
    description: j['description']?.toString() ?? '',
    createdAt: DateTime.tryParse(j['created_at']?.toString() ?? ''),
  );
}
