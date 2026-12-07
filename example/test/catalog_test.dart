import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ListTile;
import 'package:flutter_test/flutter_test.dart';
import 'package:kvideo_example/main.dart';

void main() {
  testWidgets('catalog supports narrow screens and labels Android-only demos', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.binding.setSurfaceSize(const Size(375, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const ExampleApp());
    expect(find.text('Quick start'), findsOneWidget);
    final hybrid = find.text('Hybrid rendering');
    await tester.scrollUntilVisible(hybrid, 180);
    final tile = find.ancestor(of: hybrid, matching: find.byType(ListTile));
    expect(tester.widget<ListTile>(tile).enabled, isFalse);

    await tester.scrollUntilVisible(find.text('Offline library'), 230);
    expect(find.text('Offline library'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
