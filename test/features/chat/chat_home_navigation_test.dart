import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/core/widgets/glass_surface.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/features/chat/widgets/chat_header.dart';
import 'package:towork/features/chat/widgets/chat_model_button.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  for (final skin in AppearanceSkin.values) {
    for (final conversation in [false, true]) {
      testWidgets('小窗和高键盘始终可切换模型，保留输入状态 $skin 已有会话 $conversation', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 640);
        tester.view.viewPadding = const FakeViewPadding(top: 24);
        tester.view.padding = const FakeViewPadding(top: 24);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentAppearanceSkinProvider.overrideWithValue(skin),
              whiteLightEnabledProvider.overrideWithValue(
                skin == AppearanceSkin.standard,
              ),
            ],
            child: const ToWorkApp(),
          ),
        );
        await tester.pumpAndSettle();
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(ToWorkApp)),
        );
        expect(find.byType(ChatHeaderFade), findsNothing);
        if (conversation) {
          scope.read(currentSessionIdProvider.notifier).state = scope
              .read(sessionListProvider)
              .first
              .id;
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
        await tester.pumpAndSettle();
        final field = find.byKey(const ValueKey('chat-text-input'));
        final input = find.descendant(
          of: field,
          matching: find.byType(EditableText),
        );
        final editor = tester.state<EditableTextState>(input);
        final controller = tester.widget<TextField>(field).controller!;
        const value = TextEditingValue(
          text: '明天去哪里',
          selection: TextSelection(baseOffset: 2, extentOffset: 4),
        );
        controller.value = value;
        await tester.pumpAndSettle();
        final add = find.byKey(const ValueKey('add-attachment'));
        final send = find.byTooltip('发送消息');
        expect(find.byType(ChatModelButton), findsNothing);
        for (final (width, available) in [
          (390, 190),
          (320, 106),
          (360, 140),
          (390, 210),
          (390, 360),
        ]) {
          tester.view.physicalSize = Size(width.toDouble(), 640);
          tester.view.viewInsets = FakeViewPadding(bottom: 616.0 - available);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(tester.state<EditableTextState>(input), same(editor));
          expect(controller.value, value);
          for (final control in [field, add, send]) {
            expect(
              control.hitTestable(),
              findsOneWidget,
              reason: '$width x $available',
            );
          }
          expect(find.bySemanticsLabel('附件和模型'), findsOneWidget);
          expect(tester.getSize(add).shortestSide, greaterThanOrEqualTo(48));
          expect(
            tester.getCenter(add).dy,
            closeTo(tester.getCenter(field).dy, .1),
          );
          expect(
            tester.getCenter(send).dy,
            closeTo(tester.getCenter(field).dy, .1),
          );
          if (available == 106) {
            expect(tester.getSize(add).width, 48);
            await tester.longPress(add);
            await tester.pumpAndSettle();
            final picker = find.byKey(const ValueKey('model-picker'));
            expect(picker.hitTestable(), findsOneWidget);
            expect(tester.getRect(picker).bottom, lessThanOrEqualTo(130));
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(picker, findsNothing);
            expect(controller.value, value);
          }
        }
      });
    }
  }

  for (final conversation in [false, true]) {
    testWidgets('横屏键盘打开时多行草稿和发送按钮均可用，已有会话 $conversation', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 390);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const ProviderScope(child: ToWorkApp()));
      await tester.pumpAndSettle();
      if (conversation) {
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ToWorkApp)),
        );
        container.read(currentSessionIdProvider.notifier).state = container
            .read(sessionListProvider)
            .first
            .id;
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
      await tester.pumpAndSettle();
      tester.view.viewPadding = const FakeViewPadding(top: 24);
      tester.view.padding = const FakeViewPadding(top: 24);
      tester.view.viewInsets = const FakeViewPadding(bottom: 236);
      final input = find.byKey(const ValueKey('chat-text-input'));
      const draft = '第一行\n第二行\n第三行\n第四行\n第五行';
      await tester.enterText(input, draft);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final send = find.byTooltip('发送消息');
      expect(send.hitTestable(), findsOneWidget);
      expect(tester.getRect(send).bottom, lessThanOrEqualTo(154));
      expect(input.hitTestable(), findsOneWidget);
      const selection = TextSelection(baseOffset: 4, extentOffset: 7);
      final editor = tester.widget<TextField>(input);
      expect(editor.focusNode!.hasFocus, isTrue);
      editor.controller!.selection = selection;
      await tester.pumpAndSettle();
      tester.view.viewInsets = FakeViewPadding.zero;
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      final restored = tester.widget<TextField>(input);
      expect(restored.controller!.text, draft);
      expect(restored.controller!.selection, selection);
      expect(restored.focusNode!.hasFocus, isTrue);
      expect(
        find.byKey(const ValueKey('chat-header-menu')).hitTestable(),
        findsOneWidget,
      );
      tester.view.physicalSize = const Size(844, 390);
      tester.view.viewInsets = const FakeViewPadding(bottom: 266);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final compact = tester.widget<TextField>(input);
      expect(compact.controller!.text, draft);
      expect(compact.controller!.selection, selection);
      expect(compact.focusNode!.hasFocus, isTrue);
      expect(send.hitTestable(), findsOneWidget);
    });
  }

  testWidgets('faded actions cannot receive taps between the floating rails', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                ),
              ),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ChatHeaderFade(desktop: false),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(120, 32));
    expect(taps, 0);
    await tester.tapAt(const Offset(120, 70));
    expect(taps, 1);
  });

  testWidgets('messages scroll behind the translucent header controls', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: ToWorkApp()));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ToWorkApp)),
    );
    container.read(currentSessionIdProvider.notifier).state = container
        .read(sessionListProvider)
        .first
        .id;
    await tester.pumpAndSettle();
    final list = tester.getRect(
      find.byKey(const ValueKey('chat-message-list')),
    );
    final header = tester.getRect(find.byType(ChatHeader));
    expect(list.top, header.top);
    final fade = find.byKey(const ValueKey('chat-header-fade'));
    expect(tester.getRect(fade).top, list.top);
    expect(tester.getRect(fade).bottom, greaterThan(header.bottom));
    final decoration =
        tester.widget<DecoratedBox>(fade).decoration as BoxDecoration;
    final ramp = decoration.gradient! as LinearGradient;
    expect(ramp.colors[1].a, greaterThan(.90));
    expect(ramp.colors.last.a, 0);
    expect(
      find.byKey(const ValueKey('chat-header-menu')).hitTestable(),
      findsOneWidget,
    );
    final glass = tester.widget<GlassSurface>(
      find.byKey(const ValueKey('chat-header-glass')),
    );
    expect(glass.opacity, lessThan(.7));
    expect(glass.blur, 18);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'composer model, keyboard and workspace return preserve the draft',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            modelAccountsProvider.overrideWith((ref) {
              throw StateError(
                'Demo UI must not open the production account store',
              );
            }),
          ],
          child: const ToWorkApp(),
        ),
      );
      await tester.pumpAndSettle();
      final voice = find.byKey(const ValueKey('voice-input'));
      expect(
        find.descendant(
          of: voice,
          matching: find.byIcon(LucideIcons.audioLines),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: voice,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color == Colors.transparent,
          ),
        ),
        findsOneWidget,
      );
      for (final target in [
        find.byTooltip('打开菜单'),
        find.byKey(const ValueKey('add-attachment')),
        find.byKey(const ValueKey('switch-to-keyboard')),
        find.byKey(const ValueKey('voice-input')),
      ]) {
        final size = tester.getSize(target);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      final composer = tester.getRect(
        find.byKey(const ValueKey('chat-composer')),
      );
      expect(composer.height, closeTo(56, .1));
      expect(find.byType(ChatModelButton), findsNothing);
      final plus = tester.getRect(find.byKey(const ValueKey('add-attachment')));
      expect(plus.center.dy, closeTo(composer.center.dy, .1));
      expect(find.text('工作'), findsNothing);
      expect(find.text('资料'), findsNothing);
      expect(composer.bottom, closeTo(834, .01));
      await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('chat-text-input'));
      await tester.enterText(field, '回来后继续写这段草稿');
      await tester.pump();
      expect(tester.getSize(find.byTooltip('发送消息')).height, 48);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('打开菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('待办'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ToWorkApp)),
      );
      container.read(appRouterProvider).pop();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, '回来后继续写这段草稿');
      expect(tester.takeException(), isNull);
    },
  );
}
