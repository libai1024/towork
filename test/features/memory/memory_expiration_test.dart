import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/domain/models/memory.dart';
import 'package:towork/features/memory/widgets/memory_detail_sheet.dart';
import 'package:towork/features/memory/widgets/memory_edit_sheet.dart';
import 'package:towork/features/memory/widgets/memory_list_row.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

final _now = DateTime(2027, 3, 13, 23, 59, 55);

MemoryEntry _entry(DateTime? expiry) => MemoryEntry(
  id: 'first',
  content: '下周整理笔记',
  type: MemoryType.event,
  createdAt: _now.toUtc(),
  updatedAt: _now.toUtc(),
  expiresAt: expiry?.toUtc(),
);

Future<BuildContext> _mount(
  WidgetTester tester,
  DateTime Function() now, {
  double scale = 1,
  String language = 'zh',
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 660);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [workspaceNowProvider.overrideWithValue(now)],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale(language),
        home: const Scaffold(body: Text('打开')),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.text('打开'));
}

void main() {
  test('memory deadlines count local dates across clock changes', () {
    for (final month in [3, 11]) {
      final day = month == 3 ? 14 : 7;
      final start = DateTime(2027, month, day, 0, 30);
      final next = DateTime(2027, month, day + 1);
      expect(_entry(next).daysUntilExpiry(start), 1);
      expect(_entry(next).daysUntilExpiry(start.toUtc()), 1);
    }
  });

  testWidgets('today never reads as zero days remaining', (tester) async {
    final now = DateTime(2027, 3, 13, 21);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: MemoryListRow(
            entry: _entry(_now),
            now: now,
            onTap: () {},
            onLongPress: () {},
          ),
        ),
      ),
    );
    expect(find.textContaining('今天失效'), findsOneWidget);
  });

  testWidgets('an open detail shows local dates and expires at midnight', (
    tester,
  ) async {
    var current = _now;
    final context = await _mount(tester, () => current);
    showMemoryDetailSheet(
      context,
      entry: _entry(DateTime(2027, 3, 14)),
      typeLabel: '事件',
    );
    await tester.pumpAndSettle();
    expect(find.text('2027年3月13日'), findsNWidgets(2));
    expect(find.textContaining('2027年3月14日'), findsOneWidget);
    expect(find.textContaining('已过期'), findsNothing);
    current = DateTime(2027, 3, 14);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.textContaining('已过期'), findsOneWidget);
  });

  for (final lang in ['zh', 'en', 'ja']) {
    testWidgets('all three detail actions fit mobile twofold text in $lang', (
      tester,
    ) async {
      final context = await _mount(
        tester,
        () => _now,
        scale: 2,
        language: lang,
      );
      final detail = showMemoryDetailSheet(
        context,
        entry: _entry(DateTime(2027, 3, 14)),
        typeLabel: '事件',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final delete = find.text(context.strings.deleteLabel);
      await tester.ensureVisible(delete);
      await tester.pumpAndSettle();
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(await detail, MemoryDetailAction.delete);
    });
  }

  for (final existing in [false, true]) {
    testWidgets(
      'expiry picker uses a future local date including existing far deadlines ($existing)',
      (tester) async {
        final now = DateTime(2027, 10, 20, 0, 15);
        final context = await _mount(tester, () => now);
        final exact = DateTime(2042, 5, 8, 15, 27, 36);
        final draft = showMemoryEditSheet(
          context,
          existing: _entry(existing ? exact : null),
        );
        await tester.pumpAndSettle();
        final control = find.bySemanticsLabel(RegExp('记忆时效'));
        await tester.ensureVisible(control);
        await tester.tap(control);
        await tester.pumpAndSettle();
        await tester.tap(find.text('自定义日期'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final calendar = tester.widget<CalendarDatePicker>(
          find.byType(CalendarDatePicker),
        );
        expect(calendar.firstDate, DateTime(2027, 10, 21));
        expect(
          calendar.initialDate,
          existing ? DateTime(2042, 5, 8) : DateTime(2027, 11, 19),
        );
        await tester.tap(
          find.text(MaterialLocalizations.of(context).okButtonLabel),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(
          (await draft)?.expiresAt,
          existing ? exact.toUtc() : DateTime(2027, 11, 19),
        );
      },
    );
  }
}
