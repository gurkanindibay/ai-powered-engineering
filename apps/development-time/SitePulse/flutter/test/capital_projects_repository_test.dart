import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_capital_projects_repository.dart';
import 'package:sitepulse_domain/domain/models/capital_project_commands.dart';

void main() {
  test(
    'lists projects for the requested site and parses decimal strings',
    () async {
      final repository = ApiCapitalProjectsRepository(
        client: SitePulseApiClient(
          baseUrlOverride: 'https://sitepulse.test',
          transport: MockClient((request) async {
            expect(request.method, 'GET');
            expect(request.url.path, '/api/v1/capital-projects');
            expect(request.url.queryParameters, {'site_id': 'site-12'});
            return http.Response(
              jsonEncode([
                {
                  'id': 'project-1',
                  'site_id': 'site-12',
                  'title': 'Lift modernization',
                  'total_budget': '1234.56',
                  'status': 'ACTIVE',
                  'target_start_date': '2026-12-05',
                },
              ]),
              200,
            );
          }),
        ),
      );

      final projects = await repository.projects(siteId: 'site-12');

      expect(projects, hasLength(1));
      expect(projects.single.id, 'project-1');
      expect(projects.single.totalBudget, Decimal.parse('1234.56'));
    },
  );

  test(
    'creates projects with typed decimal and installment payloads',
    () async {
      final repository = ApiCapitalProjectsRepository(
        client: SitePulseApiClient(
          baseUrlOverride: 'https://sitepulse.test',
          transport: MockClient((request) async {
            expect(request.method, 'POST');
            expect(request.url.path, '/api/v1/capital-projects');
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['total_budget'], '8000');
            expect(body['contract_amount'], '7500');
            expect(body['installments'], [
              {
                'installment_number': 1,
                'total_installments': 1,
                'due_date': '2026-12-20',
                'installment_budget': '8000',
                'percentage': '100',
              },
            ]);
            return http.Response(
              jsonEncode({
                'id': 'project-2',
                'site_id': 'site-12',
                'title': 'Roof repair',
                'total_budget': body['total_budget'],
                'contract_amount': body['contract_amount'],
                'status': 'ACTIVE',
                'target_start_date': '2026-12-05',
              }),
              201,
            );
          }),
        ),
      );
      final draft = CapitalProjectDraft(
        siteId: 'site-12',
        title: 'Roof repair',
        category: 'ROOF_FACADE',
        totalBudget: Decimal.parse('8000.00'),
        allocationBasis: 'BY_LAND_SHARE',
        targetStartDate: DateTime(2026, 12, 5),
        contractAmount: Decimal.parse('7500.00'),
        installments: [
          CapitalProjectInstallmentDraft(
            number: 1,
            total: 1,
            dueDate: DateTime(2026, 12, 20),
            budget: Decimal.parse('8000.00'),
            percentage: Decimal.fromInt(100),
          ),
        ],
      );

      final project = await repository.createProject(draft);

      expect(project.id, 'project-2');
      expect(project.totalBudget, Decimal.parse('8000.00'));
    },
  );

  test('records disbursements with decimal strings', () async {
    final repository = ApiCapitalProjectsRepository(
      client: SitePulseApiClient(
        baseUrlOverride: 'https://sitepulse.test',
        transport: MockClient((request) async {
          expect(request.method, 'POST');
          expect(
            request.url.path,
            '/api/v1/capital-projects/project-1/disbursements',
          );
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['amount'], '1250.5');
          expect(body['disbursement_date'], '2026-12-05');
          return http.Response(
            jsonEncode({
              'id': 'disbursement-1',
              'project_id': 'project-1',
              'milestone_name': body['milestone_name'],
              'amount': body['amount'],
              'disbursement_date': body['disbursement_date'],
              'recipient_name': body['recipient_name'],
              'recipient_iban': body['recipient_iban'],
              'disbursement_method': body['disbursement_method'],
            }),
            201,
          );
        }),
      ),
    );

    final disbursement = await repository.recordDisbursement(
      'project-1',
      CapitalDisbursementDraft(
        milestoneName: 'Materials',
        amount: Decimal.parse('1250.50'),
        disbursementDate: DateTime(2026, 12, 5),
        recipientName: 'Contractor',
        recipientIban: 'TR000000000000000000000001',
        disbursementMethod: 'BANK_TRANSFER',
      ),
    );

    expect(disbursement.id, 'disbursement-1');
    expect(disbursement.amount, Decimal.parse('1250.50'));
  });
}
