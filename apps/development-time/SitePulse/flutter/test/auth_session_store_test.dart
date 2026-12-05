import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse/ui/features/auth/view_models/auth_session_store.dart';

void main() {
  test('notifies listeners when session and authentication state change', () {
    final store = AuthSessionStore();
    addTearDown(store.dispose);

    var notifications = 0;
    store.addListener(() => notifications++);

    store.userSession = store.userSession.copyWith(role: UserRole.siteManager);
    store.isAuthenticated = true;
    store.authMessage = 'Signed in';

    expect(store.userSession.role, UserRole.siteManager);
    expect(store.isAuthenticated, isTrue);
    expect(store.authMessage, 'Signed in');
    expect(notifications, 3);
  });
}
