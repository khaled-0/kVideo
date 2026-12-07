import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter/material.dart' show ListTile, TextField;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kvideo/kvideo.dart';
import 'package:kvideo_example/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('clear HLS download restores, plays and can be removed', (
    tester,
  ) async {
    final id = 'smoke-${DateTime.now().microsecondsSinceEpoch}';
    final api = DownloadManagerApi();
    addTearDown(() async {
      if (await api.getStatusFor(id) != null) {
        await api
            .remove(id)
            .timeout(const Duration(seconds: 3), onTimeout: () {});
      }
    });
    await tester.pumpWidget(const ExampleApp());
    final library = find.widgetWithText(ListTile, 'Offline library');
    await tester.scrollUntilVisible(library, 300);
    await tester.tap(library);
    await _waitFor(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), id);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.tap(find.text('HLS sample'));
    final row = find.byKey(ValueKey(id));
    await _waitFor(tester, row);
    final offline = find.descendant(
      of: row,
      matching: find.text('Play offline'),
    );
    await _waitFor(tester, offline, limit: const Duration(seconds: 80));

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.ensureVisible(library);
    await tester.tap(library);
    await _waitFor(tester, offline);
    await tester.ensureVisible(offline);
    await _waitFor(tester, offline.hitTestable());
    await tester.tap(offline);
    await _waitFor(tester, find.text('Play download').hitTestable());
    await tester.tap(find.text('Play download'));
    await _waitFor(tester, find.text('Pause'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _waitFor(tester, row);
    final remove = find.descendant(of: row, matching: find.text('Remove'));
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await _waitFor(tester, row, disappears: true);
  });
}

Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration limit = const Duration(seconds: 30),
  bool disappears = false,
}) async {
  final timeout = Stopwatch()..start();
  while (finder.evaluate().isEmpty != disappears && timeout.elapsed < limit) {
    await tester.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  expect(finder, disappears ? findsNothing : findsOneWidget);
}
