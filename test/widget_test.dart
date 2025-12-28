// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:task_manager/main.dart';

void main() {
  testWidgets('Counter increments smoke test', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const TaskManagerApp());

    // Verify the app shows the main header
    expect(find.text('My Tasks'), findsOneWidget);

    // Tap the FAB to open add dialog
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    // Dialog shown
    expect(find.text('Add task'), findsOneWidget);
  });
}
