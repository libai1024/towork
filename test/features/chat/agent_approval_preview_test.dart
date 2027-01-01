import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:towork/domain/ai/approval_choice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/agent/agent_approval_actions.dart';
import 'package:towork/core/agent/approval_choice_summary.dart';
import 'package:towork/core/agent/agent_change_preview.dart';
import 'package:towork/core/widgets/ai_component_card.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  Future<void> mount(
    WidgetTester tester,
    Widget widget, {
    String lang = 'zh',
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 288,
                    child: AiComponentCard(child: widget),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('review retains the specific accepted and declined items', (
    tester,
  ) async {
    await mount(
      tester,
      const ApprovalChoiceSummary(
        choices: [
          {
            'operation': 'edit',
            'title': '采购',
            'scope': 'current',
            'rejected': false,
          },
          {'operation': 'delete', 'title': '发票', 'rejected': true},
        ],
      ),
      scale: 1.8,
    );
    expect(find.textContaining('已确认'), findsOneWidget);
    expect(find.textContaining('采购 仅本次'), findsOneWidget);
    expect(find.textContaining('已拒绝'), findsOneWidget);
    expect(find.textContaining('发票'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('creation shows the title once and keeps meaningful fields', (
    tester,
  ) async {
    await mount(
      tester,
      const AgentChangePreview(
        change: {
          'operation': 'create',
          'after': {
            'title': '提交清单',
            'status': 'pending',
            'priority': 'none',
            'tags': <String>[],
            'remind_rules': <JsonObject>[],
            'steps': [
              {'title': '核对附件', 'done': false},
            ],
            'note': 'none',
          },
        },
      ),
    );
    expect(find.text('新增 提交清单'), findsOneWidget);
    expect(find.textContaining('标题'), findsNothing);
    expect(find.textContaining('优先级'), findsNothing);
    expect(find.textContaining('提醒'), findsNothing);
    expect(find.textContaining('状态'), findsNothing);
    expect(find.textContaining('→'), findsNothing);
    expect(find.text('步骤：1. 核对附件'), findsOneWidget);
    expect(find.text('备注：none'), findsOneWidget);
  });

  testWidgets('editing preserves cleared values and priority changes', (
    tester,
  ) async {
    await mount(
      tester,
      const AgentChangePreview(
        change: {
          'operation': 'edit',
          'before': {
            'data': {'title': '交付', 'note': '含附件', 'priority': 'high'},
          },
          'after': {
            'title': '交付',
            'note': '',
            'priority': 'none',
            'tags': <String>[],
          },
        },
      ),
    );
    expect(find.text('备注：含附件 → 无'), findsOneWidget);
    expect(find.text('优先级：高 → 无'), findsOneWidget);
    expect(find.textContaining('标签'), findsNothing);
  });

  const row = <String, Object?>{
    'business_table': {
      'name': '采购账本',
      'fields': [
        {'id': 'name', 'type': 'text', 'name': '物品'},
        {'id': 'cost', 'type': 'money', 'unit': '元', 'name': '价格'},
        {'id': 'paid', 'type': 'boolean', 'name': '付款'},
      ],
    },
    'mutation': {'entity_id': 'r-17'},
  };
  testWidgets(
    'row rename identifies the original record, preserves cleared cells and warnings',
    (tester) async {
      await mount(
        tester,
        const AgentChangePreview(
          change: {
            ...row,
            'operation': 'edit',
            'before': {
              'data': {
                'values': {'name': '原支架', 'cost': '50', 'paid': true},
              },
            },
            'after': {
              'values': {'name': '新支架', 'cost': null, 'paid': false},
            },
            'uncertain_field_ids': ['cost'],
          },
        ),
      );
      expect(find.text('原支架'), findsOneWidget);
      expect(find.textContaining('r-17'), findsNothing);
      expect(find.text('物品：原支架 → 新支架'), findsOneWidget);
      expect(find.textContaining('50 →'), findsOneWidget);
      expect(find.text('付款：是 → 否'), findsOneWidget);
      expect(find.textContaining('不确定'), findsOneWidget);
    },
  );

  testWidgets('修改跨日时间时按本地时区显示，日期字段不加时区', (tester) async {
    const early = '2026-12-31T17:40:00Z';
    const late = '2026-12-31T18:15:30Z';
    await mount(
      tester,
      const AgentChangePreview(
        change: {
          'business_table': {
            'name': '采购台账',
            'fields': [
              {'id': 'eta', 'type': 'datetime', 'name': '交付时间'},
              {'id': 'date', 'type': 'date', 'name': '计划日'},
            ],
          },
          'operation': 'edit',
          'mutation': {'entity_id': 'r-10'},
          'before': {
            'data': {
              'values': {'eta': early, 'date': '2026-12-30'},
            },
          },
          'after': {
            'values': {'eta': late, 'date': '2026-12-31'},
          },
        },
      ),
    );
    final from = DateFormat('yyyy-MM-dd HH:mm')
        .format(DateTime.parse(early).toLocal());
    final to = DateFormat('yyyy-MM-dd HH:mm:ss')
        .format(DateTime.parse(late).toLocal());
    expect(find.text('交付时间：$from → $to'), findsOneWidget);
    expect(find.text('计划日：2026-12-30 → 2026-12-31'), findsOneWidget);
    expect(find.textContaining('T17:40'), findsNothing);
  });

  testWidgets('非首列的长文本保留字段名和完整明细，决策摘要有界', (tester) async {
    final note = '核对箱单🙂' * 125;
    final change = <String, Object?>{
      'operation': 'create',
      'business_table': {
        'name': '采购台账',
        'fields': [
          {'id': 'name', 'type': 'text', 'name': '品名'},
          {'id': 'memo', 'type': 'text', 'name': '备注'},
        ],
      },
      'after': {
        'values': {'memo': note},
      },
      'mutation': {'entity_id': 'r-11'},
    };
    await mount(
      tester,
      SingleChildScrollView(child: AgentChangePreview(change: change)),
    );
    expect(find.text('备注：$note'), findsOneWidget);
    final choice = approvalChoice(change, rejected: false);
    final title = choice['title'] as String;
    expect(title.characters.length, lessThanOrEqualTo(49));
    expect(title, endsWith('…'));
    expect(title, isNot(contains('�')));
    await mount(tester, ApprovalChoiceSummary(choices: [choice]));
    expect(find.textContaining('备注：$title'), findsOneWidget);
  });

  for (final language in ['zh', 'ja', 'en']) {
    testWidgets('长选项和必填标志在窄屏大字号下完整可读 $language', (tester) async {
      await mount(
        tester,
        const AgentChangePreview(
          change: {
            'operation': 'create',
            'table_intent': {},
            'after': {
              'name': '采购',
              'fields': [
                {
                  'id': 'sort',
                  'type': 'selection',
                  'name': '分类',
                  'required': true,
                  'options': ['办公耗材', '测试治具', '服务器配件', '网络专线', '印刷物料'],
                },
              ],
            },
          },
        ),
        lang: language,
        scale: 2,
      );
      expect(find.textContaining('印刷物料'), findsOneWidget);
      final required = find.text(strings.required);
      expect(tester.getSize(required).width, greaterThan(41));
      expect(tester.getSize(required).height, lessThan(50));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('row removal retains previous data and fallback identity', (
    tester,
  ) async {
    await mount(
      tester,
      const AgentChangePreview(
        change: {
          ...row,
          'operation': 'delete',
          'before': {
            'data': {
              'values': {'cost': '42.00', 'paid': false},
            },
          },
          'after': null,
        },
      ),
    );
    expect(find.textContaining('r-17'), findsNothing);
    expect(find.text('价格（元）：42.00'), findsOneWidget);
    expect(find.textContaining('→'), findsNothing);
  });

  testWidgets('recurring changes expand inside the real card surface', (
    tester,
  ) async {
    await mount(
      tester,
      const AgentChangePreview(
        change: <String, Object?>{
          'operation': 'edit',
          'scope': 'current',
          'after': {'title': '周复盘'},
          'effects': <JsonObject>[
            {
              'kind': 'todo',
              'operation': 'create',
              'after': {'title': '核对事项'},
            },
          ],
        },
      ),
    );
    await tester.tap(find.text('查看全部变更'));
    await tester.pumpAndSettle();
    expect(find.text('新增 核对事项'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['zh', 'ja', 'en']) {
    testWidgets('多选拒绝和确认在大字号窄屏都可见且包含作用数量 $language', (tester) async {
      var approved = 0, denied = 0;
      await mount(
        tester,
        AgentApprovalActions(
          selected: 17,
          total: 20,
          replyText: '仅供测试',
          onConfirm: () => approved++,
          onReject: () => denied++,
          onCancel: () {},
        ),
        lang: language,
        scale: 2.3,
      );
      final confirm = find.byKey(const ValueKey('agent-approve'));
      final reject = find.byKey(const ValueKey('agent-reject'));
      for (final button in [confirm, reject]) {
        expect(button.hitTestable(), findsOneWidget);
        expect(
          find.descendant(of: button, matching: find.textContaining('17')),
          findsOneWidget,
        );
        expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
        await tester.tap(button);
      }
      expect([approved, denied], [1, 1]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'approval actions share a narrow row in English, secondary actions stay reachable',
    (tester) async {
      var confirmed = 0, rejected = 0, refreshed = 0, cancelled = 0;
      await mount(
        tester,
        AgentApprovalActions(
          selected: 2,
          total: 3,
          replyText: 'Summary',
          onConfirm: () => confirmed++,
          onReject: () => rejected++,
          onRefresh: () => refreshed++,
          onCancel: () => cancelled++,
        ),
        lang: 'en',
        scale: 1.6,
      );
      final approve = find.byKey(const ValueKey('agent-approve'));
      final reject = find.byKey(const ValueKey('agent-reject'));
      expect(
        tester.getCenter(approve).dy,
        closeTo(tester.getCenter(reject).dy, 1),
      );
      expect(tester.getSize(approve).height, greaterThanOrEqualTo(44));
      await tester.tap(approve);
      await tester.tap(reject);
      final more = find.byKey(const ValueKey('agent-approval-more'));
      for (final label in ['Refresh changes', 'Cancel request']) {
        await tester.tap(more);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect([confirmed, rejected, refreshed, cancelled], [1, 1, 1, 1]);
      expect(tester.takeException(), isNull);
    },
  );
}
