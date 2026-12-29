import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/chat_bootstrap_provider.dart';
import 'package:towork/app/free_workspace_bootstrap.dart';
import 'package:towork/app/local_profile_provider.dart';
import 'package:towork/app/navigation_requests.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/workspace_command_provider.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/local_profile.dart';
import 'package:towork/features/settings/assistant_preferences_page.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import 'support/free/fake_workspace.dart';

class _ProfileStore implements LocalProfileStore {
  final _profile = LocalProfile(
    id: 'fixture',
    nickname: '测试用户',
    version: 1,
    createdAt: DateTime.utc(2026, 11, 14),
  );
  @override
  Future<LocalProfile> loadOrCreateProfile() async => _profile;
  @override
  Future<LocalProfile> renameProfile(
    String name, {
    required int expectedVersion,
  }) async => _profile;
}

class _DelayedStore extends FixturePreferencesStore {
  final ready = Completer<void>();
  int updates = 0;

  @override
  Future<AppPreferences> update(
    Map<String, Object?> changes, {
    required int expectedVersion,
  }) async {
    updates++;
    await ready.future;
    return super.update(changes, expectedVersion: expectedVersion);
  }
}

void main() {
  late FixturePreferencesStore preferences;
  setUp(() => preferences = FixturePreferencesStore());

  Future<void> mount(WidgetTester tester, String location) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localChatLoaderProvider.overrideWith((ref) async => null),
          appPreferencesStoreProvider.overrideWith((ref) async => preferences),
          workspaceCommandStoreProvider.overrideWith(
            (ref) async => EmptyWorkspaceStore(),
          ),
          localProfileStoreProvider.overrideWith(
            (ref) async => _ProfileStore(),
          ),
          initialAppLocationProvider.overrideWithValue(location),
        ],
        child: const FreeWorkspaceBootstrap(child: ToWorkApp()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('设置页进入助手偏好，保存说明与常用词后摘要随之更新', (tester) async {
    await mount(tester, AppRoutes.settings);
    final row = find.text('助手偏好');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(find.text('未设置'), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(AssistantPreferencesPage), findsOneWidget);

    // 没有改动时不能保存。
    final save = find.byKey(const ValueKey('save-assistant-instructions'));
    await tester.tap(save);
    await tester.pump();
    expect(preferences.value.customInstructions, '');

    await tester.enterText(
      find.byKey(const ValueKey('assistant-instructions')),
      '  回答简短一点\n称呼我老王  ',
    );
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(preferences.value.customInstructions, '回答简短一点\n称呼我老王');
    expect(find.text('已保存，下一次对话起生效'), findsOneWidget);

    final input = find.byKey(const ValueKey('assistant-word-input'));
    final add = find.byKey(const ValueKey('assistant-word-add'));
    await tester.enterText(input, ' ToWork ');
    await tester.pump();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(preferences.value.speechVocabulary, ['ToWork']);
    expect(find.byKey(const ValueKey('assistant-word-ToWork')), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);

    // 键盘回车同样添加；大小写不同的重复词被拒绝。
    await tester.enterText(input, '嘉立创');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(input, 'towork');
    await tester.pump();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(preferences.value.speechVocabulary, ['ToWork', '嘉立创']);
    expect(find.text('「towork」已经在列表里'), findsOneWidget);
    expect(find.textContaining('语音词库 2/200'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('删除常用词 ToWork'));
    await tester.pumpAndSettle();
    expect(preferences.value.speechVocabulary, ['嘉立创']);
    expect(find.byKey(const ValueKey('assistant-word-ToWork')), findsNothing);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('放弃这次编辑？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, 'towork');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃编辑'));
    await tester.pumpAndSettle();
    expect(find.byType(AssistantPreferencesPage), findsNothing);
    expect(find.text('已写说明 1 个常用词'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶部保存接收未点加号的常用词，与说明一起校验和写入', (tester) async {
    await mount(tester, AppRoutes.assistantPreferences);
    final input = find.byKey(const ValueKey('assistant-word-input'));
    final instructions = find.byKey(const ValueKey('assistant-instructions'));
    final save = find.byKey(const ValueKey('save-assistant-instructions'));

    await tester.enterText(input, '  ToWork  ');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(preferences.value.speechVocabulary, ['ToWork']);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);

    await tester.enterText(instructions, '请用简体中文');
    await tester.enterText(input, 'towork');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('「towork」已经在列表里'), findsOneWidget);
    expect(preferences.value.customInstructions, isEmpty);
    expect(preferences.value.speechVocabulary, ['ToWork']);

    await tester.enterText(input, '灵感库');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(preferences.value.customInstructions, '请用简体中文');
    expect(preferences.value.speechVocabulary, ['ToWork', '灵感库']);
  });

  testWidgets('直接打开路由：载入已保存的内容，说明页讲清每轮发送什么', (tester) async {
    preferences.value = const AppPreferences(
      version: 3,
      customInstructions: '周末不安排工作',
      speechVocabulary: ['ToWork', '周报'],
    );
    await mount(tester, AppRoutes.assistantPreferences);
    expect(find.byType(AssistantPreferencesPage), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AssistantPreferencesPage)),
    );
    expect(
      container
          .read(appRouterProvider)
          .namedLocation(AppRouteNames.assistantPreferences),
      AppRoutes.assistantPreferences,
    );
    expect(find.text('周末不安排工作'), findsOneWidget);
    expect(find.byKey(const ValueKey('assistant-word-周报')), findsOneWidget);
    expect(find.textContaining('最多 12 条进行中待办'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('直接进入助手偏好后关闭空表单会回到设置', (tester) async {
    await mount(tester, AppRoutes.assistantPreferences);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('放弃这次编辑？'), findsNothing);
    expect(find.byType(AssistantPreferencesPage), findsNothing);
    expect(find.text('助手偏好'), findsOneWidget);
  });

  testWidgets('外部跳转保留说明草稿，明确丢弃后才切走', (tester) async {
    await mount(tester, AppRoutes.assistantPreferences);
    final context = tester.element(find.byType(AssistantPreferencesPage));
    final container = ProviderScope.containerOf(context);
    final nav = container.read(appNavigationRequestsProvider);
    final input = find.byKey(const ValueKey('assistant-instructions'));
    await tester.enterText(input, '给我简短的建议');
    var accepted = false;
    nav.go(AppRoutes.home, onAccepted: () => accepted = true);
    await tester.pumpAndSettle();
    expect(find.text('放弃这次编辑？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(accepted, isFalse);
    expect(tester.widget<TextField>(input).controller!.text, '给我简短的建议');
    nav.go(AppRoutes.home, onAccepted: () => accepted = true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃编辑'));
    await tester.pumpAndSettle();
    expect(accepted, isTrue);
    expect(preferences.value.customInstructions, isEmpty);
    expect(input, findsNothing);
  });

  testWidgets('跨窗口更新只刷新尚未动过的说明', (tester) async {
    await mount(tester, AppRoutes.assistantPreferences);
    final context = tester.element(find.byType(AssistantPreferencesPage));
    final container = ProviderScope.containerOf(context);
    final state = container.read(appPreferencesSnapshotProvider.notifier);
    final input = find.byKey(const ValueKey('assistant-instructions'));
    state.state = const AppPreferences(version: 2, customInstructions: '简短');
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, '简短');
    await tester.enterText(input, '本窗口正在编辑');
    state.state = const AppPreferences(version: 3, customInstructions: '详细');
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, '本窗口正在编辑');
  });

  testWidgets('词库写入中忽略重复提交和系统返回，完成后可直接关闭', (tester) async {
    final pending = _DelayedStore();
    preferences = pending;
    await mount(tester, AppRoutes.assistantPreferences);
    final input = find.byKey(const ValueKey('assistant-word-input'));
    await tester.enterText(input, '香樟');
    await tester.pump();
    final add = find.byKey(const ValueKey('assistant-word-add'));
    await tester.tap(add);
    await tester.tap(add);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(pending.updates, 1);
    expect(find.text('放弃这次编辑？'), findsNothing);
    expect(input, findsOneWidget);
    pending.ready.complete();
    await tester.pumpAndSettle();
    expect(preferences.value.speechVocabulary, ['香樟']);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(input, findsNothing);
  });

  test('摘要文案', () {
    expect(assistantPreferencesSummary(const AppPreferences()), '未设置');
    expect(
      assistantPreferencesSummary(
        const AppPreferences(customInstructions: '  \n '),
      ),
      '未设置',
    );
    expect(
      assistantPreferencesSummary(
        const AppPreferences(customInstructions: '简短'),
      ),
      '已写说明',
    );
    expect(
      assistantPreferencesSummary(
        const AppPreferences(speechVocabulary: ['a', 'b', 'c']),
      ),
      '3 个常用词',
    );
  });
}
