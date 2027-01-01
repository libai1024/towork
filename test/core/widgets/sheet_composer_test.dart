import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/core/widgets/sheet_composer.dart';
import 'package:towork/domain/models/memory.dart';
import 'package:towork/features/data_tables/widgets/data_table_type_sheet.dart';
import 'package:towork/features/memory/widgets/memory_edit_sheet.dart';
import 'package:towork/features/memory/widgets/memory_type_sheet.dart';
import 'package:towork/theme/app_theme.dart';

Future<void> _open(
  WidgetTester tester,
  void Function(BuildContext) open,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(740, 360);
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(AppToast.dismiss);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => open(context),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, launch) in <(String, void Function(BuildContext))>[
    ('memory', (context) => showMemoryEditSheet(context)),
    (
      'memory kind',
      (context) => showMemoryTypeSheet(context, MemoryKind.builtIn),
    ),
    ('table type', showCreateDataTableTypeSheet),
  ]) {
    testWidgets(
      'the $name editor preserves the IME composition and focus through the keyboard transition',
      (tester) async {
        await _open(tester, launch);
        final field = find.byType(TextField).first;
        await tester.showKeyboard(field);
        const pending = TextEditingValue(
          text: '我的jihua',
          selection: TextSelection.collapsed(offset: 7),
          composing: TextRange(start: 2, end: 7),
        );
        tester.testTextInput.updateEditingValue(pending);
        await tester.pump();
        final before = tester.state<EditableTextState>(
          find.byType(EditableText).first,
        );
        for (final inset in [230.0, 96.0, 230.0, 0.0]) {
          tester.view.viewInsets = FakeViewPadding(bottom: inset);
          await tester.pumpAndSettle();
          expect(
            tester.state<EditableTextState>(find.byType(EditableText).first),
            same(before),
          );
          expect(tester.widget<TextField>(field).controller!.value, pending);
          expect(before.widget.focusNode.hasFocus, isTrue);
          expect(tester.takeException(), isNull);
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃这次编辑？'), findsOneWidget);
        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, pending.text);
      },
    );
  }

  testWidgets(
    'pending saves block closing immediately and failed writes are retryable',
    (tester) async {
      final pending = Completer<bool>();
      var calls = 0;
      await _open(
        tester,
        (context) => showMemoryEditSheet(
          context,
          onSave: (draft) async {
            calls++;
            return calls == 1 ? pending.future : true;
          },
        ),
      );
      await tester.enterText(find.byType(TextField), '别忘了这件事');
      await tester.pump();
      await tester.tap(find.byTooltip('保存'));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SheetComposer), findsOneWidget);
      expect(find.text('放弃这次编辑？'), findsNothing);
      pending.complete(false);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '别忘了这件事',
      );
      await tester.tap(find.byTooltip('保存'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.byType(SheetComposer), findsNothing);
    },
  );
}
