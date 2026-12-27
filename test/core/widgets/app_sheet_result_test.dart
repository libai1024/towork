import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/app_sheet.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  for (final width in [390.0, 1000.0]) {
    testWidgets(
      'a covered sheet returns its own typed result at width $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 740);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: Text('原页面')),
          ),
        );
        final page = tester.element(find.text('原页面'));
        final pending = AppSheet.show<int>(page, child: const Text('编辑任务'));
        await tester.pumpAndSettle();
        final editor = tester.element(find.text('编辑任务'));
        final other = AppSheet.show<String>(
          editor,
          child: const Text('查看其他信息'),
        );
        await tester.pumpAndSettle();
        AppSheet.finish(editor, 42);
        await tester.pumpAndSettle();
        expect(find.text('查看其他信息'), findsOneWidget);
        expect(await pending, 42);
        AppSheet.finish(editor, 43);
        await tester.pumpAndSettle();
        expect(find.text('查看其他信息'), findsOneWidget);
        AppSheet.finish(tester.element(find.text('查看其他信息')), '保留');
        await tester.pumpAndSettle();
        expect(await other, '保留');
        expect(find.text('原页面'), findsOneWidget);
        expect(Navigator.canPop(page), isFalse);
      },
    );
  }
}
