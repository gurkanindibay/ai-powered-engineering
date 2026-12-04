import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/repositories/capital_projects_repository.dart';
import 'package:sitepulse/ui/features/capital_projects/view_models/capital_projects_controller.dart';

void main() {
  test('loads resident fixture projects and clears feature state', () async {
    final controller = CapitalProjectsController(
      repository: _UnusedCapitalProjectsRepository(),
      isTestMode: true,
    );
    addTearDown(controller.dispose);

    var notifications = 0;
    controller.addListener(() => notifications++);

    final projects = await controller.fetchResidentCapitalProjects('site-1');

    expect(projects, isNotEmpty);
    expect(controller.residentCapitalProjects, projects);
    expect(notifications, 1);

    controller.clear();

    expect(controller.residentCapitalProjects, isEmpty);
    expect(controller.capitalProjects, isEmpty);
    expect(controller.activeCapitalProject, isNull);
    expect(notifications, 2);
  });
}

class _UnusedCapitalProjectsRepository implements CapitalProjectsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected repository call: ${invocation.memberName}');
}
