@Tags(['core'])
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse_data/data/datasources/payments_phase3_remote_datasource.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/services/payments_phase2_api.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse/ui/design_system/sp_error_state.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final response in [
    http.Response('An account with this email address already exists', 400),
    http.Response(
      jsonEncode({
        'error': {
          'code': 'EMAIL_NOT_AVAILABLE',
          'message': 'Address unavailable',
        },
      }),
      409,
    ),
  ]) {
    test(
      'site form retains localized error after toast consumption (${response.statusCode})',
      () async {
        final previousTransport = ApiClient.transport;
        var calls = 0;
        final transport = MockClient((request) async {
          if (request.method != 'POST' ||
              request.url.path != '/api/v1/saas/sites') {
            return http.Response('[]', 200);
          }
          calls++;
          return calls == 1
              ? response
              : http.Response(
                  jsonEncode({
                    'site_id': 'site-9',
                    'temporary_password': 'test-password',
                  }),
                  201,
                );
        });
        ApiClient.transport = transport;
        final controller = DashboardController();
        addTearDown(() {
          controller.dispose();
          ApiClient.transport = previousTransport;
          transport.close();
        });
        controller.addListener(() {
          if (controller.authMessage != null) controller.clearAuthMessage();
        });
        Future<bool> register() => controller.registerNewSite(
          name: 'Test Site',
          city: 'Test City',
          address: 'Test Street',
          adminName: 'Site Manager',
          adminEmail: 'manager@example.test',
          adminPhone: '05321234567',
        );
        expect(await register(), isFalse);
        expect(controller.authMessage, isNull);
        expect(
          controller.lastSiteRegistrationError,
          'Bu e-posta adresi başka bir hesapta kullanılıyor.',
        );
        expect(await register(), isTrue);
        expect(controller.lastSiteRegistrationError, isNull);
      },
    );
  }

  test(
    'resident details use the server day count rather than the device calendar',
    () async {
      final previousTransport = ApiClient.transport;
      final transport = MockClient((request) async {
        if (request.url.path.endsWith('/dashboard')) {
          return http.Response(
            jsonEncode({
              'total_debt': '1423.33',
              'is_overdue': true,
              'dues': [
                {
                  'id': 'due-1',
                  'period': 'Test period',
                  'principal_amount': '1400.00',
                  'delay_penalty': '23.33',
                  'total_amount': '1423.33',
                  'due_date': '2000-01-01',
                  'status': 'OVERDUE',
                  'days_overdue': 10,
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });
      ApiClient.transport = transport;
      final controller = DashboardController();
      addTearDown(() {
        controller.dispose();
        ApiClient.transport = previousTransport;
        transport.close();
      });
      await controller.fetchResidentDashboard('unit-1');
      expect(controller.primaryDues.daysOverdue, 10);
      expect(controller.primaryDues.delayPenalty.toString(), '23.33');
    },
  );
  group('Standardized Error Management - Flutter Tests', () {
    test('ApiException correctly identifies error categories and details', () {
      final notFound = ApiException(
        message: 'Kayıt bulunamadı',
        statusCode: 404,
        code: 'RESOURCE_NOT_FOUND',
        traceId: 'req-123',
      );
      expect(notFound.isNotFound, isTrue);
      expect(notFound.isValidation, isFalse);
      expect(notFound.statusCode, 404);
      expect(notFound.code, 'RESOURCE_NOT_FOUND');
      expect(notFound.traceId, 'req-123');

      final validation = ApiException(
        message: 'Doğrulama hatası',
        statusCode: 400,
        code: 'VALIDATION_FAILED',
        details: {
          'field_errors': [
            {'field': 'sender_iban', 'message': 'Geçersiz IBAN'},
            {'field': 'amount', 'message': 'Tutar sıfırdan büyük olmalıdır'},
          ],
        },
      );
      expect(validation.isValidation, isTrue);
      expect(validation.isConflict, isFalse);
      expect(validation.fieldErrors('sender_iban'), ['Geçersiz IBAN']);
      expect(validation.fieldErrors('amount'), [
        'Tutar sıfırdan büyük olmalıdır',
      ]);
      expect(validation.fieldErrors('unknown'), isEmpty);
    });

    test('ApiClient.decode successfully parses 2xx JSON payload', () {
      final response = http.Response(
        json.encode({'status': 'ok', 'id': 42}),
        200,
      );
      final decoded = ApiClient.decode(response);
      expect(decoded, isA<Map<String, dynamic>>());
      expect(decoded['status'], 'ok');
      expect(decoded['id'], 42);
    });

    test(
      'ApiClient.decode throws ApiException for standardized error envelope',
      () {
        final envelope = {
          'error': {
            'code': 'CONFLICT',
            'message': 'Dönem aidatı zaten tahakkuk ettirilmiş.',
            'trace_id': 'req-987',
            'timestamp': '2026-11-08T18:00:00Z',
            'details': {'period_id': 105},
          },
        };
        final response = http.Response(
          json.encode(envelope),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

        try {
          ApiClient.decode(response);
          fail('Expected ApiException to be thrown');
        } on ApiException catch (e) {
          expect(e.statusCode, 409);
          expect(e.isConflict, isTrue);
          expect(e.code, 'CONFLICT');
          expect(e.message, 'Dönem aidatı zaten tahakkuk ettirilmiş.');
          expect(e.traceId, 'req-987');
          expect(e.details?['period_id'], 105);
        }
      },
    );

    test('transport fallback errors localize by HTTP code in the UI layer', () {
      try {
        ApiClient.decode(http.Response('', 503));
        fail('Expected ApiException to be thrown');
      } on ApiException catch (error) {
        expect(error.code, 'HTTP_503');
        expect(error.message, isEmpty);
        expect(
          AppStrings.localizedErrorMessage(error.code, fallback: error.message),
          contains('Hizmet geçici olarak kullanılamıyor'),
        );
      }
      expect(
        AppStrings.localizedErrorMessage('HTTP_409'),
        contains('mevcut kayıtla veya durumla çakışıyor'),
      );
      expect(
        AppStrings.localizedErrorMessage(null, fallback: ''),
        'Bir hata oluştu.',
      );
    });

    test(
      'user error messages preserve backend details and FormatException copy',
      () {
        const validationMessage =
            'Geçerli bir T.C. kimlik numarası giriniz (11 hane).';
        expect(
          AppStrings.userErrorMessage(
            const ApiException(
              message: validationMessage,
              statusCode: 400,
              code: 'VALIDATION_FAILED',
            ),
          ),
          validationMessage,
        );
        expect(
          AppStrings.userErrorMessage(
            const FormatException('Geçerli bir Excel (.xlsx) dosyası değil.'),
          ),
          'Geçerli bir Excel (.xlsx) dosyası değil.',
        );
      },
    );

    test('invalid registration unit explains how to resolve the address', () {
      final message = AppStrings.registrationApprovalErrorMessage(
        const ApiException(
          message: 'Conflict',
          statusCode: 409,
          code: 'REGISTRATION_INVALID_UNIT',
        ),
      );
      expect(message, contains('Daire kayıtlarını düzeltin'));
      expect(message, contains('başvuruyu reddedin'));
    });

    test('registration person mismatch explains the conflict', () {
      final message = AppStrings.registrationApprovalErrorMessage(
        const ApiException(
          message: 'Conflict',
          statusCode: 409,
          code: 'REGISTRATION_PERSON_NAME_MISMATCH',
        ),
      );
      expect(message, contains('adı başvurudaki adla eşleşmiyor'));
      expect(message, contains('adı düzeltin'));
      expect(message, contains('başvuruyu reddedin'));
    });

    // covers: SC-06-01-02
    test('known English authorization reasons are localized', () {
      const cases = <String, String>{
        'Not your mandate': 'Bu ödeme talimatı size ait değil.',
        'The link is invalid or has expired': 'Bağlantı geçersiz veya süresi dolmuş. Yeni bir bağlantı için site yöneticinizle iletişime geçin.',
        'The person who recorded the invoice cannot approve it (four-eyes)': 'Faturayı kaydeden kişi onaylayamaz; farklı bir yönetici onayı gerekir.',
        'You can only move your own (advance-17) advance':
            'Yalnızca size ait avans kaydını (advance-17) taşıyabilirsiniz.',
        'Email and password are required.': 'E-posta ve parola zorunludur.',
      };

      for (final entry in cases.entries) {
        expect(
          AppStrings.userErrorMessage(
            ApiException(
              message: entry.key,
              statusCode: 403,
              code: 'PERMISSION_DENIED',
            ),
          ),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('fixed generic backend errors use Turkish code messages', () {
      expect(
        AppStrings.localizedErrorMessage(
          'DATABASE_ERROR',
          fallback: 'A data persistence error occurred.',
        ),
        'Sunucuda bir hata meydana geldi. Sistem yöneticisine bildirildi.',
      );
      expect(
        AppStrings.localizedErrorMessage(
          'RATE_LIMITED',
          fallback:
              'Too many authentication attempts. Please wait before retrying.',
        ),
        'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.',
      );
    });

    test('password verification and reset wording is consistent', () {
      const passwordChangeCode = 'PASSWORD_CHANGE_REQUIRED';
      const stepUpCode = 'STEP_UP_REQUIRED';
      final passwordChange = AppStrings.localizedErrorMessage(
        passwordChangeCode,
      );
      final passwordChangeFromBackend = AppStrings.userErrorMessage(
        const ApiException(
          message: 'Password change required',
          statusCode: 403,
          code: passwordChangeCode,
        ),
      );
      final stepUp = AppStrings.localizedErrorMessage(stepUpCode);
      final stepUpFromBackend = AppStrings.userErrorMessage(
        const ApiException(
          message: 'Recent password verification required',
          statusCode: 403,
          code: stepUpCode,
        ),
      );

      expect(passwordChangeFromBackend, passwordChange);
      expect(stepUpFromBackend, stepUp);
      expect(passwordChange, contains('şifrenizi'));
      expect(stepUp, contains('şifrenizi'));
    });

    testWidgets('direct error toast localizes empty HTTP fallback', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => SpToast.exception(
                  context,
                  const ApiException(
                    message: '',
                    statusCode: 503,
                    code: 'HTTP_503',
                  ),
                ),
                child: const Text('Show error'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show error'));
      await tester.pump();

      expect(
        find.text(
          'Hizmet geçici olarak kullanılamıyor. Lütfen daha sonra tekrar deneyin.',
        ),
        findsOneWidget,
      );
    });

    test('malformed API responses use a localized application error code', () {
      try {
        ApiClient.decode(http.Response('not-json', 200));
        fail('Expected InvalidServerResponseException to be thrown');
      } on InvalidServerResponseException catch (error) {
        expect(error.code, 'INVALID_SERVER_RESPONSE');
        expect(
          AppStrings.localizedErrorMessage(error.code, fallback: error.message),
          contains('beklenmeyen bir yanıt'),
        );
      }
    });

    test('phase 3 datasource preserves shared HTTP error metadata', () async {
      final client = SitePulseApiClient(
        transport: MockClient((_) async => http.Response('', 503)),
      );
      final datasource = PaymentsPhase3RemoteDatasource(client: client);

      await expectLater(
        datasource.privacyStatus(),
        throwsA(
          isA<ApiFailure>()
              .having((error) => error.statusCode, 'statusCode', 503)
              .having((error) => error.code, 'code', 'HTTP_503')
              .having((error) => error.message, 'message', isEmpty),
        ),
      );
    });

    test('ApiClient.decode gracefully handles legacy or plain text error responses', () {
      final plainResponse = http.Response('Sender IBAN cannot be empty.', 400);

      try {
        ApiClient.decode(plainResponse);
        fail('Expected ApiException to be thrown');
      } on ApiException catch (e) {
        expect(e.statusCode, 400);
        expect(e.isValidation, isTrue);
        expect(e.message, 'Sender IBAN cannot be empty.');
      }
    });

    test('PaymentsPhase2Api backwards compatibility with ApiFailure', () {
      final failure = ApiFailure(
        404,
        'Belge bulunamadı',
        code: 'NOT_FOUND',
        traceId: 'req-444',
      );
      expect(failure, isA<ApiException>());
      expect(failure, isA<AppException>());
      expect(failure.status, 404);
      expect(failure.statusCode, 404);
      expect(failure.code, 'NOT_FOUND');
    });

    test(
      'AppStrings.localizedErrorMessage translates standard codes to Turkish',
      () {
        expect(
          AppStrings.localizedErrorMessage('AUTHENTICATION_REQUIRED'),
          contains('Oturum açmanız gerekiyor'),
        );
        expect(
          AppStrings.localizedErrorMessage('PERMISSION_DENIED'),
          contains('yetkiniz bulunmuyor'),
        );
        expect(
          AppStrings.localizedErrorMessage('RESOURCE_NOT_FOUND'),
          contains('bulunamadı'),
        );
        expect(
          AppStrings.localizedErrorMessage('NETWORK_ERROR'),
          contains('İnternet bağlantısı kurulamadı'),
        );
        expect(
          AppStrings.localizedErrorMessage(
            'CUSTOM_UNKNOWN_CODE',
            fallback: 'Özel hata',
          ),
          'Özel hata',
        );
      },
    );

    test('duplicate identity errors are localized for code and plain-text responses', () {
      const expected = 'Bu e-posta adresi başka bir hesapta kullanılıyor.';
      expect(
        AppStrings.localizedErrorMessage('EMAIL_ALREADY_EXISTS'),
        expected,
      );
      expect(
        AppStrings.localizedErrorMessage(
          null,
          fallback: 'An account with this email address already exists: resident@example.test',
        ),
        expected,
      );
      expect(
        AppStrings.localizeBackendMessage(
          'duplicate key value violates unique constraint "uq_users_active_email_lower"',
        ),
        expected,
      );
    });

    testWidgets('SpErrorState displays message and calls retry callback', (
      tester,
    ) async {
      var retryCalled = false;
      final exception = ApiException(
        message: 'An internal server error occurred.',
        statusCode: 500,
        code: 'INTERNAL_SERVER_ERROR',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpErrorState(
              error: exception,
              onRetry: () => retryCalled = true,
            ),
          ),
        ),
      );

      expect(find.text('Bir Sorun Oluştu'), findsOneWidget);
      expect(
        find.text(
          'Sunucuda bir hata meydana geldi. Sistem yöneticisine bildirildi.',
        ),
        findsOneWidget,
      );
      expect(find.text('Tekrar Dene'), findsOneWidget);

      await tester.tap(find.text('Tekrar Dene'));
      await tester.pump();
      expect(retryCalled, isTrue);
    });

    testWidgets('SpToast.exception displays translated error message', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  SpToast.exception(context, const NetworkException());
                },
                child: const Text('Tıkla'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Tıkla'));
      await tester.pump(); // Start animation
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining('İnternet bağlantısı kurulamadı'),
        findsOneWidget,
      );
    });
  });
}
