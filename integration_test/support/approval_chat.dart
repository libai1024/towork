import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> sendApprovalPrompt(WidgetTester tester, String text) async {
  final keyboard = find.byKey(const ValueKey('switch-to-keyboard'));
  if (keyboard.evaluate().isNotEmpty) {
    await tester.tap(keyboard);
    await tester.pumpAndSettle();
  }
  final input = find.byKey(const ValueKey('chat-text-input'));
  // An unfocused mobile composer accepts taps on its voice gesture surface.
  await tester.tapAt(tester.getCenter(input));
  await tester.pumpAndSettle();
  await tester.enterText(input, text);
  await tester.pump();
  await tester.testTextInput.receiveAction(TextInputAction.send);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
}

Future<void> undoApprovalRun(WidgetTester tester) async {
  final undo = find.byTooltip('撤销本次全部修改').last;
  await tester.ensureVisible(undo);
  await tester.pumpAndSettle();
  await tester.tap(undo);
  await tester.pumpAndSettle();
}
