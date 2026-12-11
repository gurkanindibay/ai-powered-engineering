import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/professionals/professionals_page.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/models/professional_models.dart';
import 'package:sitepulse_domain/domain/repositories/professional_repository.dart';

import 'support/fake_person_repository.dart';

class _FakeRepository implements ProfessionalRepository {
  _FakeRepository(this.accounts);

  List<ProfessionalAccount> accounts;
  final invited = <(String, UserRole, DataAgreement?)>[];
  final removed = <String>[];

  @override
  Future<List<ProfessionalAccount>> list() async => accounts;

  @override
  Future<bool> invite({
    required String email,
    required String fullName,
    required UserRole role,
    DataAgreement? agreement,
  }) async {
    invited.add((email, role, agreement));
    return true;
  }

  @override
  Future<bool> resend(String userId, UserRole role) async => true;

  @override
  Future<void> remove(String userId, UserRole role) async {
    removed.add(userId);
    accounts = const [];
  }

  @override
  Future<void> recordAgreement(String userId, DataAgreement agreement) async {}

  @override
  Future<List<AccountProfile>> profiles() async => const [];

  @override
  Future<void> switchProfile(String siteId, UserRole role) async {}

  @override
  Future<Map<String, dynamic>> currentUser() async => const {};
}

const _waiting = ProfessionalAccount(
  userId: '7',
  fullName: 'Deniz Kaya',
  email: 'deniz@example.test',
  role: UserRole.accountant,
  activated: false,
  hasAccess: false,
);

void main() {
  Future<void> open(WidgetTester tester, _FakeRepository repository) async {
    await tester.pumpWidget(
      MaterialApp(home: ProfessionalsPage(repository: repository)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows what an accountant still lacks', (tester) async {
    await open(tester, _FakeRepository(const [_waiting]));

    expect(find.text('Davet bekliyor'), findsOneWidget);
    expect(find.text('Sözleşme eksik · erişim yok'), findsOneWidget);
    expect(find.text('Sözleşmeyi kaydet'), findsOneWidget);
  });

  testWidgets('invites the chosen person as auditor', (tester) async {
    final repository = _FakeRepository(const []);
    await tester.pumpWidget(
      MaterialApp(
        home: InviteProfessionalPage(
          repository: repository,
          people: FakePersonRepository({3: 'Ada Er'}),
          initialPerson: const PersonSummary(
            personId: 3,
            fullName: 'Ada Er',
            email: 'person3@example.test',
            phone: '',
            role: 'HOME_OWNER',
            ownedUnits: 1,
            occupiedUnits: 0,
            login: PersonLogin.active,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(UserRole.auditor.displayName));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_send_invitation')));
    await tester.pumpAndSettle();

    expect(repository.invited, [('person3@example.test', UserRole.auditor, null)]);
  });

  testWidgets('removes access only after a confirmation', (tester) async {
    final repository = _FakeRepository(const [_waiting]);
    await open(tester, repository);

    await tester.tap(find.text('Kaldır'));
    await tester.pumpAndSettle();
    expect(repository.removed, isEmpty);
    await tester.tap(find.text('Kaldır').last);
    await tester.pumpAndSettle();

    expect(repository.removed, ['7']);
  });
}
