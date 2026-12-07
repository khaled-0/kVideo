import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kvideo/kvideo.dart';
import 'package:kvideo_example/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('MP4 plays and keeps its view when switching fullscreen', (
    tester,
  ) async {
    await tester.pumpWidget(const ExampleApp());
    await tester.tap(find.text('Player controls'));
    await _waitFor(tester, find.text('Play sample'));
    await tester.tap(find.text('Play sample'));
    await _waitFor(tester, find.text('Pause'));

    final videoBefore = tester.element(find.byType(PlayerView));
    await tester.ensureVisible(find.text('Fullscreen'));
    await tester.tap(find.text('Fullscreen'));
    await _waitFor(tester, find.byTooltip('Exit fullscreen'));
    final videoAfter = tester.element(find.byType(PlayerView));
    expect(identical(videoBefore, videoAfter), isTrue);

    await tester.tap(find.byTooltip('Exit fullscreen'));
    await _waitFor(tester, find.text('Pause'));
    await tester.ensureVisible(find.text('Pause'));
    await tester.tap(find.text('Pause'));
    await _waitFor(tester, find.text('Resume'));
    await tester.pageBack();
    await _waitFor(tester, find.text('kVideo Lab'));
  });
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  final timeout = Stopwatch()..start();
  while (finder.evaluate().isEmpty &&
      timeout.elapsed < const Duration(seconds: 30)) {
    await tester.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  expect(finder, findsOneWidget);
}
