import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/features/chat/widgets/chat_model_button.dart';
import 'package:towork/main.dart';

void main() {
  Finder byKey(String key) => find.byKey(ValueKey(key));
  final add = byKey('add-attachment');
  final field = byKey('chat-text-input');
  final voice = byKey('voice-input');
  final composer = byKey('chat-composer');
  final picker = byKey('model-picker');

  Future<void> mount(
    WidgetTester tester, {
    String locale = 'zh',
    double scale = 1,
    bool winter = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentAppearanceSkinProvider.overrideWithValue(
            winter ? AppearanceSkin.winterPlush : AppearanceSkin.standard,
          ),
          appPreferencesSnapshotProvider.overrideWith(
            (ref) => AppPreferences(
              language: locale,
              fontScale: scale,
              theme: 'light',
              inputMode: 'keyboard',
            ),
          ),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final locale in ['zh', 'ja', 'en']) {
    testWidgets('单行输入和语音的两端控件都至少 48，支持大字和窄屏 $locale', (tester) async {
      await mount(tester, locale: locale, scale: 1.6, winter: locale == 'ja');
      for (final mode in ['keyboard', 'voice']) {
        final action = byKey(
          mode == 'keyboard' ? 'switch-to-voice' : 'switch-to-keyboard',
        );
        final rect = tester.getRect(composer);
        expect(rect.height, lessThan(105));
        expect(find.byType(ChatModelButton), findsNothing);
        for (final item in [add, voice, action]) {
          final box = tester.getRect(item);
          expect(item.hitTestable(), findsOneWidget);
          expect(box.shortestSide, greaterThanOrEqualTo(48));
          expect(rect.contains(box.center), isTrue);
        }
        expect(
          tester.getCenter(add).dy,
          closeTo(tester.getCenter(action).dy, .1),
        );
        expect(
          tester.getRect(voice).left,
          greaterThanOrEqualTo(tester.getRect(add).right),
        );
        expect(
          tester.getRect(voice).right,
          lessThanOrEqualTo(tester.getRect(action).left),
        );
        expect(tester.takeException(), isNull);
        await tester.tap(action);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    });
  }

  testWidgets('长文自然增高，收起键盘后保留文字和高度，清空恢复单行', (tester) async {
    await mount(tester);
    final compact = tester.getSize(composer).height;
    expect(compact, closeTo(56, .5));
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(byKey('composer-model-menu'));
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(field));
    await tester.pumpAndSettle();
    final editor = tester.widget<TextField>(field);
    expect(editor.focusNode!.hasFocus, isTrue);
    const longText = '第一行\n第二行\n第三行';
    await tester.enterText(field, longText);
    await tester.pumpAndSettle();
    final grown = tester.getSize(composer).height;
    expect(grown, greaterThan(compact + 32));
    final send = find.byTooltip('发送消息');
    expect(
      tester.getRect(send).bottom,
      closeTo(tester.getRect(composer).bottom - 4, .1),
    );
    expect(
      tester.getRect(add).bottom,
      closeTo(tester.getRect(send).bottom, .1),
    );
    editor.focusNode!.unfocus();
    await tester.pumpAndSettle();
    expect(editor.controller!.text, longText);
    expect(tester.getSize(composer).height, grown);
    editor.controller!.text = List.filled(60, '一段文字').join('\n');
    await tester.pumpAndSettle();
    expect(
      tester.getSize(composer).height,
      inInclusiveRange(grown, grown + 30),
    );
    expect(send.hitTestable(), findsOneWidget);
    editor.controller!.clear();
    await tester.pumpAndSettle();
    expect(tester.getSize(composer).height, compact);
    expect(find.text('尽管问…'), findsOneWidget);
    expect(voice.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('长草稿独占一行，换模型、缩小窗口和清空时保留编辑器', (tester) async {
    await mount(tester);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    final editable = find.descendant(
      of: field,
      matching: find.byType(EditableText),
    );
    final state = tester.state<EditableTextState>(editable);
    await tester.tapAt(tester.getCenter(field));
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(field).controller!;
    const value = TextEditingValue(
      text: '整理下周会议纪要\n发给产品组',
      selection: TextSelection(baseOffset: 2, extentOffset: 5),
    );
    controller.value = value;
    await tester.pumpAndSettle();
    final model = find.byType(ChatModelButton);
    expect(model.hitTestable(), findsOneWidget);
    expect(
      tester.getRect(field).bottom,
      lessThanOrEqualTo(tester.getRect(add).top),
    );
    expect(tester.getSize(field).width, greaterThan(300));
    expect(tester.state<EditableTextState>(editable), same(state));
    await tester.tap(model);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(controller.value, value);
    tester.view.viewInsets = const FakeViewPadding(bottom: 690);
    await tester.pumpAndSettle();
    expect(model, findsNothing);
    expect(find.byTooltip('发送消息').hitTestable(), findsOneWidget);
    expect(tester.state<EditableTextState>(editable), same(state));
    expect(controller.value, value);
    tester.view.viewInsets = FakeViewPadding.zero;
    controller.text = '在手机上输入一段不会手动换行的文字' * 4;
    await tester.pumpAndSettle();
    expect(model.hitTestable(), findsOneWidget);
    controller.clear();
    await tester.pumpAndSettle();
    expect(model, findsNothing);
    expect(tester.getSize(composer).height, closeTo(56, .5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('加号菜单与长按入口指向同一模型，换会话后旧菜单不会唤起选择器', (tester) async {
    await mount(tester);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ToWorkApp)),
    );
    await tester.longPress(add);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    final choose = byKey('composer-model-menu');
    expect(choose.hitTestable(), findsOneWidget);
    scope.read(currentSessionIdProvider.notifier).state = 'another';
    await tester.pumpAndSettle();
    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
