import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/residents/sp_directory_scaffold.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget buildDirectory(List<String> items) => MaterialApp(
    restorationScopeId: 'directory_test',
    home: Scaffold(
      body: SpDirectoryScaffold<String>(
        restorationId: 'directory',
        resultKey: items.length,
        items: items,
        header: const Text('Directory filters'),
        emptyState: const Text('No matches'),
        itemBuilder: (context, item, index) =>
            ListTile(key: Key('directory_row_$item'), title: Text(item)),
      ),
    ),
  );

  // covers: SC-12-02-01
  testWidgets(
    'when a directory page advances then it shows the next page range',
    (tester) async {
      final items = List<String>.generate(40, (index) => 'Unit ${index + 1}');
      await tester.pumpWidget(buildDirectory(items));
      await tester.pumpAndSettle();

      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Sonraki sayfa'));
      await tester.pumpAndSettle();

      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('Unit 26'), findsOneWidget);
    },
  );

  // covers: SC-12-02-02
  testWidgets(
    'when page density changes then the directory page count updates',
    (tester) async {
      final items = List<String>.generate(40, (index) => 'Unit ${index + 1}');
      await tester.pumpWidget(buildDirectory(items));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('50 / sayfa').last);
      await tester.pumpAndSettle();

      expect(find.text('1 / 1'), findsOneWidget);
    },
  );

  // covers: SC-12-02-08
  testWidgets(
    'when the app restores then the selected directory page and density persist',
    (tester) async {
      final items = List<String>.generate(120, (index) => 'Unit ${index + 1}');
      await tester.pumpWidget(buildDirectory(items));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('50 / sayfa').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sonraki sayfa'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);

      await tester.restartAndRestore();
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButton<int>), findsOneWidget);
      expect(
        tester
            .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .value,
        50,
      );
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.text('Unit 51'), findsOneWidget);
    },
  );

  // covers: SC-12-02-03
  testWidgets(
    'when the viewport is narrow then the pager wraps without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        buildDirectory(
          List<String>.generate(35, (index) => 'Unit ${index + 1}'),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(SpDirectoryScaffold<String>), findsOneWidget);
    },
  );

  testWidgets(
    'when the keyboard opens then the directory search keeps focus and text',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      const searchKey = Key('directory_search');
      final searchController = TextEditingController();
      addTearDown(searchController.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpDirectoryScaffold<int>(
              restorationId: 'directory_keyboard_test',
              items: List<int>.generate(30, (index) => index),
              header: TextField(key: searchKey, controller: searchController),
              emptyState: const Text('No matches'),
              itemBuilder: (context, item, index) =>
                  ListTile(title: Text('Unit $item')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(searchKey));
      await tester.enterText(find.byKey(searchKey), 'Unit 14');
      await tester.pump();
      final focusedNode = FocusManager.instance.primaryFocus;
      expect(focusedNode, isNotNull);

      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();

      expect(find.byKey(searchKey), findsOneWidget);
      expect(FocusManager.instance.primaryFocus, same(focusedNode));
      expect(FocusManager.instance.primaryFocus!.hasFocus, isTrue);
      expect(searchController.text, 'Unit 14');

      tester.view.resetViewInsets();
      tester.view.physicalSize = const Size(390, 650);
      await tester.pumpAndSettle();

      expect(FocusManager.instance.primaryFocus, same(focusedNode));
      expect(FocusManager.instance.primaryFocus!.hasFocus, isTrue);
      expect(searchController.text, 'Unit 14');
    },
  );

  // covers: SC-12-02-04
  testWidgets(
    'when a directory contains one or ten thousand units then only visible rows are built',
    (tester) async {
      for (final count in [1000, 10000]) {
        var builtRows = 0;
        final items = List<int>.generate(count, (index) => index);
        await tester.pumpWidget(
          MaterialApp(
            restorationScopeId: 'directory_scale_test',
            home: Scaffold(
              body: SpDirectoryScaffold<int>(
                key: ValueKey('scale_$count'),
                restorationId: 'directory_scale_$count',
                items: items,
                header: const Text('Directory filters'),
                emptyState: const Text('No matches'),
                itemBuilder: (context, item, index) {
                  builtRows++;
                  return ListTile(title: Text('Unit $item'));
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(builtRows, lessThan(25));
        expect(find.text('Unit ${count - 1}'), findsNothing);
      }
    },
  );
}
