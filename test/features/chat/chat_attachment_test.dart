import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/attachment_provider.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/attachment_store.dart';
import 'package:towork/data/platform/mobile_media_picker.dart';
import 'package:towork/domain/attachments/local_image.dart';
import 'package:towork/features/chat/view_models/chat_drafts.dart';
import 'package:towork/features/chat/widgets/chat_input_bar.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/image_fixture.dart';

/// 无 IO 的附件库替身：只覆盖输入栏用到的三个入口
///（in-memory 数据库从不查询，仅满足构造签名）。
class _FakeStore extends AttachmentStore {
  _FakeStore(this.png)
    : super(
        AppDatabase(NativeDatabase.memory()),
        Directory('.'),
        _NoopPreparer(),
      );

  final Uint8List png;
  int imports = 0;
  int removals = 0;
  Completer<Uint8List>? preview;

  @override
  Future<ImageAttachment> importForChat(SelectedImage selected) async {
    imports++;
    return ImageAttachment(
      id: 'image_chat_1',
      inputId: 'image_input_chat_1',
      tableId: '',
      displayName: selected.name,
      mime: 'image/png',
      originalHash: 'h1',
      originalSize: selected.bytes.length,
      modelHash: 'h2',
      modelSize: png.length,
      width: 320,
      height: 160,
      state: 'ready',
      createdAt: 0,
    );
  }

  @override
  Future<Uint8List> bytes(String id, {bool original = false}) async =>
      preview == null ? png : await preview!.future;

  @override
  Future<void> removeDraft(String id) async => removals++;
}

class _NoopPreparer implements ImagePreparer {
  @override
  Future<PreparedImage> prepare(Uint8List bytes) async {
    throw StateError('unused');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeStore store;
  ChatDrafts? workspace;
  late TextEditingController text;
  late FocusNode focus;
  late List<(String, String?, String?)> sent;

  setUp(() async {
    store = _FakeStore(await syntheticImage());
    text = TextEditingController();
    focus = FocusNode();
    sent = [];
  });
  tearDown(() async {
    if (workspace == null) {
      text.dispose();
    } else {
      workspace!.dispose();
      workspace = null;
    }
    focus.dispose();
    await store.db.close();
  });

  Future<void> mount(
    WidgetTester tester, {
    Completer<bool>? save,
    TextFileSelector? filePicker,
    bool mobile = false,
    bool withModels = false,
    double scale = 1,
    Size size = const Size(390, 844),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          attachmentStoreProvider.overrideWith((ref) async => store),
          imageSelectorProvider.overrideWith(
            (ref) => FixtureImageSelector(store.png),
          ),
          mobileImagePickerProvider.overrideWithValue(
            mobile ? MobileImagePicker() : null,
          ),
          textFileSelectorProvider.overrideWith(
            (ref) =>
                filePicker ?? _FakeTextSelector('读书笔记.txt', '第一行：读书\n第二行：思考'),
          ),
          chatAttachmentsEnabledProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ChatInputBar(
                controller: text,
                focusNode: focus,
                isGenerating: false,
                onSend: () {},
                onStop: () {},
                mobile: true,
                showModelSelector: withModels,
                onSendMessage: (content, inputId, attachmentId) async {
                  sent.add((content, inputId, attachmentId));
                  return save == null || await save.future;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> choose(WidgetTester tester, [String label = '选择图片']) async {
    await tester.tap(find.byTooltip('添加附件'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('attachment-source-$label')));
    await tester.pumpAndSettle();
  }

  void switchSession(WidgetTester tester) {
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatInputBar)),
    );
    scope.read(currentSessionIdProvider.notifier).state = 'second';
  }

  final chip = find.byKey(const ValueKey('pending-attachment-chip'));

  const sources = ['拍照', '选择图片', '文本文件'];
  Finder sourceTile(String label) => find
      .ancestor(
        of: find.byKey(ValueKey('attachment-source-$label')),
        matching: find.byType(AppPressable),
      )
      .first;

  testWidgets('手机单行输入带附件时也能换模型，不丢待发文件或草稿', (tester) async {
    await mount(
      tester,
      withModels: true,
      mobile: true,
      size: const Size(320, 560),
      scale: 1.6,
    );
    final add = find.byKey(const ValueKey('add-attachment'));
    final model = find.byKey(const ValueKey('composer-model-menu'));
    final picker = find.byKey(const ValueKey('model-picker'));
    final field = find.byKey(const ValueKey('chat-text-input'));
    await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
    await tester.pumpAndSettle();
    await tester.enterText(field, '保留这段');
    await tester.tap(add);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 316);
    await tester.pumpAndSettle();
    expect(model.hitTestable(), findsOneWidget);
    for (final label in sources) {
      final tile = sourceTile(label);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      expect(tile.hitTestable(), findsOneWidget, reason: label);
    }
    await tester.tap(sourceTile('文本文件'));
    await tester.pumpAndSettle();
    expect(chip, findsOneWidget);
    expect(text.text, '保留这段');
    expect(add.hitTestable(), findsOneWidget);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(picker.hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(chip, findsOneWidget);
    expect(text.text, '保留这段');
    expect(sent, isEmpty);
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();
    expect(sent.single.$1, allOf(contains('保留这段'), contains('读书笔记.txt')));
    expect(chip, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('取消选择文件后加号可再次打开菜单', (tester) async {
    final picker = _PendingTextSelector();
    await mount(tester, withModels: true, filePicker: picker);
    final add = find.byKey(const ValueKey('add-attachment'));
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(sourceTile('文本文件'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(340, 600);
    await tester.pumpAndSettle();
    picker.selection.complete();
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('composer-model-menu')).hitTestable(),
      findsOneWidget,
    );
    expect(chip, findsNothing);
    expect(sent, isEmpty);
  });

  testWidgets('手机附件面板贴合内容，三个等高按钮各朗读一次', (tester) async {
    await mount(tester, mobile: true, scale: 1.15);
    await tester.tap(find.byTooltip('添加附件'));
    await tester.pumpAndSettle();
    final first = tester.getRect(sourceTile(sources.first));
    for (final label in sources) {
      final tile = sourceTile(label);
      final bounds = tester.getRect(tile);
      expect(bounds.height, inInclusiveRange(48, 108));
      expect(bounds.height, first.height);
      expect(bounds.top, first.top);
      expect(tester.getSemantics(tile).label, label);
      expect(tile.hitTestable(), findsOneWidget);
    }
    expect(first.top, greaterThan(640));
  });

  testWidgets('宽屏手机横向显示时附件仍从底部展开，键盘上方可关闭', (tester) async {
    await mount(tester, mobile: true, size: const Size(915, 412));
    await tester.tap(find.byTooltip('添加附件'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 248);
    await tester.pumpAndSettle();
    for (final label in sources) {
      final tile = sourceTile(label);
      expect(tile.hitTestable(), findsOneWidget);
      expect(tester.getRect(tile).bottom, lessThanOrEqualTo(164));
    }
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('大字号小窗键盘上方可滚动到每个附件入口并选取文本文件', (tester) async {
    await mount(tester, mobile: true, scale: 2.2, size: const Size(320, 530));
    await tester.tap(find.byTooltip('添加附件'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 318);
    await tester.pumpAndSettle();
    final first = tester.getRect(sourceTile(sources.first));
    for (final label in sources) {
      final tile = sourceTile(label);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      final bounds = tester.getRect(tile);
      expect(bounds.left, first.left);
      expect(bounds.width, greaterThan(180));
      expect(bounds.height, greaterThanOrEqualTo(48));
      expect(bounds.bottom, lessThanOrEqualTo(212));
      expect(tile.hitTestable(), findsOneWidget);
    }
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(sourceTile(sources.last));
    await tester.pumpAndSettle();
    expect(chip, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> type(WidgetTester tester, String draft) async {
    text.text = draft;
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byKey(const ValueKey('chat-text-input')));
    await tester.pump();
  }

  for (final key in [
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
  ]) {
    testWidgets('回车先交给输入法选词，确认后仅发送一次 $key', (tester) async {
      await mount(tester);
      await type(tester, 'zhong');
      const composing = TextEditingValue(
        text: 'zhong',
        composing: TextRange(start: 0, end: 5),
        selection: TextSelection.collapsed(offset: 5),
      );
      tester.testTextInput.updateEditingValue(composing);
      await tester.pump();
      final handled = await tester.sendKeyEvent(key);
      await tester.pump();
      expect(handled, isFalse, reason: '选词时交还原生输入法');
      expect(sent, isEmpty);
      expect(text.value, composing);
      await tester.enterText(find.byType(TextField), '中文确认');
      await tester.sendKeyDownEvent(key);
      await tester.pump();
      text.text = '刚输入的下一条';
      await tester.pump();
      await tester.sendKeyRepeatEvent(key);
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
      expect(sent.single.$1, '中文确认');
      expect(text.text, '刚输入的下一条');
      expect(focus.hasFocus, isTrue);
    });
  }

  testWidgets('Shift 回车仅替换选区为换行，软键盘发送后保留焦点', (tester) async {
    await mount(tester);
    await type(tester, '第一行中间第二行');
    text.selection = const TextSelection(baseOffset: 5, extentOffset: 3);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(text.text, '第一行\n第二行');
    expect(text.selection, const TextSelection.collapsed(offset: 4));
    expect(sent, isEmpty);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(sent.single.$1, '第一行\n第二行');
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('附件按钮获得焦点时按回车打开选择器，不发送输入框里的文字', (tester) async {
    await mount(tester);
    await type(tester, '草稿还没写完');
    final target = find
        .descendant(
          of: find.byTooltip('添加附件'),
          matching: find.byType(GestureDetector),
        )
        .last;
    Focus.of(tester.element(target)).requestFocus();
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(text.text, '草稿还没写完');
    expect(
      find.byKey(const ValueKey('attachment-source-文本文件')),
      findsOneWidget,
    );
  });

  testWidgets('选取文本文件期间切换会话，不把旧文件带到新草稿', (tester) async {
    final picker = _PendingTextSelector();
    await mount(tester, filePicker: picker);
    await choose(tester, '文本文件');
    switchSession(tester);
    await tester.pump();
    picker.selection.complete(const SelectedTextFile('旧笔记.txt', '前一个会话'));
    await tester.pumpAndSettle();
    expect(chip, findsNothing);
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('图片已暂存，预览返回前换会话会清理图片', (tester) async {
    store.preview = Completer();
    await mount(tester);
    await choose(tester);
    expect(store.imports, 1);
    switchSession(tester);
    await tester.pump();
    store.preview!.complete(store.png);
    await tester.pumpAndSettle();
    expect(store.removals, 1);
    expect(chip, findsNothing);
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('读取缩略图失败后清理已导入的暂存图片', (tester) async {
    store.preview = Completer();
    await mount(tester);
    await choose(tester);
    store.preview!.completeError(
      const AttachmentFailure(AttachmentFailureCode.missing),
    );
    await tester.pumpAndSettle();
    expect(store.removals, 1);
    expect(chip, findsNothing);
  });

  ChatDrafts useWorkspace() {
    final drafts = ChatDrafts();
    text.dispose();
    text = drafts.forSession(null);
    workspace = drafts;
    return drafts;
  }

  for (final label in ['选择图片', '文本文件']) {
    testWidgets('同一草稿重新挂载后仍能查看和发送待发附件 $label', (tester) async {
      final drafts = useWorkspace();
      await mount(tester);
      await choose(tester, label);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(store.removals, 0);
      expect(drafts.isEmpty(), isFalse);
      await mount(tester);
      expect(chip, findsOneWidget);
      text.text = '请归纳';
      await tester.pump();
      await tester.tap(find.byTooltip('发送消息'));
      await tester.pumpAndSettle();
      expect(sent.single.$1, contains('请归纳'));
      if (label == '选择图片') {
        expect(sent.single.$3, 'image_chat_1');
      } else {
        expect(sent.single.$1, contains('第二行：思考'));
      }
      expect(chip, findsNothing);
      expect(store.removals, 0);
      expect(drafts.isEmpty(), isTrue);
    });
  }

  for (final accepted in [true, false]) {
    testWidgets('暂离页面再回来时等待原图保存结果，防止重复发送 $accepted', (tester) async {
      final drafts = useWorkspace();
      final save = Completer<bool>();
      await mount(tester, save: save);
      await choose(tester);
      await tester.tap(find.byTooltip('发送消息'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await mount(tester);
      expect(chip, findsOneWidget);
      expect(drafts.isEmpty(), isFalse);
      await tester.tap(find.byTooltip('发送消息'));
      await tester.pump();
      expect(sent, hasLength(1));
      save.complete(accepted);
      await tester.pumpAndSettle();
      expect(store.removals, 0);
      expect(chip, accepted ? findsNothing : findsOneWidget);
      expect(drafts.isEmpty(), accepted);
      if (!accepted) {
        await tester.tap(find.byKey(const ValueKey('remove-attachment')));
        await tester.pumpAndSettle();
        expect(store.removals, 1);
      }
    });
  }

  testWidgets('输入栏离开后才切会话，原图片只清理一次', (tester) async {
    final drafts = useWorkspace();
    await mount(tester);
    await choose(tester);
    await tester.pumpWidget(const SizedBox());
    expect(store.removals, 0);
    text.text = '原来的问题';
    drafts.switchSession(null, 'next');
    await tester.pump();
    expect(store.removals, 1);
    expect(text.text, '原来的问题');
    await mount(tester);
    expect(chip, findsNothing);
    expect(drafts.forSession('next').text, isEmpty);
  });

  testWidgets('直接关闭输入栏只清理未发送的暂存图片', (tester) async {
    await mount(tester);
    await choose(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(store.removals, 1);
  });

  for (final accepted in [true, false]) {
    testWidgets('保存图片期间切换会话，等待保存结果后按需清理 $accepted', (tester) async {
      final save = Completer<bool>();
      await mount(tester, save: save);
      await choose(tester);
      await tester.tap(find.byTooltip('发送消息'));
      await tester.pump();
      expect(sent, hasLength(1));
      switchSession(tester);
      await tester.pumpAndSettle();
      expect(chip, findsNothing);
      expect(store.removals, 0);
      save.complete(accepted);
      await tester.pumpAndSettle();
      expect(store.removals, accepted ? 0 : 1);
    });
  }

  testWidgets('连续点击和键盘提交同一条消息只发送一次，保留后续输入的空格', (tester) async {
    final save = Completer<bool>();
    await mount(tester, save: save);
    text.text = '你好';
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送消息'));
    await tester.tap(find.byTooltip('发送消息'));
    tester.widget<TextField>(find.byType(TextField)).onSubmitted!(text.text);
    text.text = '你好 ';
    save.complete(true);
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(text.text, '你好 ');
  });

  testWidgets('发送失败保留图片与文字并允许重新提交', (tester) async {
    final save = Completer<bool>();
    await mount(tester, save: save);
    await choose(tester);
    text.text = '再试一次';
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送消息'));
    save.complete(false);
    await tester.pumpAndSettle();
    expect(text.text, '再试一次');
    expect(chip, findsOneWidget);
    expect(store.removals, 0);
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();
    expect(sent, hasLength(2));
    expect(sent.last, sent.first);
  });

  testWidgets('保存过程中重新输入相同文字，旧回调不清除新草稿', (tester) async {
    final save = Completer<bool>();
    await mount(tester, save: save);
    text.text = '再来一条';
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送消息'));
    text.clear();
    text.text = '再来一条';
    save.complete(true);
    await tester.pumpAndSettle();
    expect(text.text, '再来一条');
  });

  testWidgets('保存尚未结束就退出，保存失败后再清理旧图片', (tester) async {
    final save = Completer<bool>();
    await mount(tester, save: save);
    await choose(tester);
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpWidget(const SizedBox());
    expect(store.removals, 0);
    save.complete(false);
    await tester.pump();
    expect(store.removals, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('图片附件：选择 → 待发条 → 发送回调带附件', (tester) async {
    await mount(tester);
    await tester.tap(find.byTooltip('添加附件'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('attachment-source-拍照')),
      findsNothing,
      reason: '桌面无相机入口',
    );
    await tester.tap(find.byKey(const ValueKey('attachment-source-选择图片')));
    await tester.pumpAndSettle();

    expect(store.imports, 1);
    expect(
      find.byKey(const ValueKey('pending-attachment-chip')),
      findsOneWidget,
    );
    expect(find.text('验收发票.png'), findsOneWidget);
    // 待发附件本身即可发送。
    expect(find.byTooltip('发送消息'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('chat-text-input')),
      '这是什么',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();

    expect(sent, hasLength(1));
    final (content, inputId, attachmentId) = sent.single;
    expect(content, '图片「验收发票.png」：这是什么');
    expect(inputId, 'image_input_chat_1');
    expect(attachmentId, 'image_chat_1');
    // 发送成功后清空输入与待发条。
    expect(text.text, isEmpty);
    expect(find.byKey(const ValueKey('pending-attachment-chip')), findsNothing);
  });

  testWidgets('文本文件附件：内容内联，附件 id 为空', (tester) async {
    await mount(tester);
    await tester.tap(find.byTooltip('添加附件'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('attachment-source-文本文件')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('pending-attachment-chip')),
      findsOneWidget,
    );
    expect(find.text('读书笔记.txt'), findsOneWidget);
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();

    expect(sent, hasLength(1));
    final (content, inputId, attachmentId) = sent.single;
    expect(content, contains('文件「读书笔记.txt」的内容'));
    expect(content, contains('第一行：读书'));
    expect(inputId, isNull);
    expect(attachmentId, isNull);
  });

  testWidgets('文本附件截断保留完整字符，发送前可看到截断提示', (tester) async {
    final prefix = '文' * 17999;
    await mount(
      tester,
      filePicker: _FakeTextSelector('摘要.txt', '$prefix👋🏽结束'),
    );
    await choose(tester, '文本文件');
    expect(find.text('仅发送文件开头部分'), findsOneWidget);
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();
    expect(sent.single.$1, '文件「摘要.txt」的内容：\n$prefix\n…（内容过长已截断）');
  });

  testWidgets('正文和文件名计入两万长度上限，完整保留用户的问题', (tester) async {
    final prompt = '先核实这份资料' * 400;
    await mount(tester, filePicker: _FakeTextSelector('报价.csv', '😀' * 12000));
    await choose(tester, '文本文件');
    text.text = prompt;
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();
    final content = sent.single.$1;
    expect(content.length, inInclusiveRange(19999, 20000));
    expect(content, startsWith('$prompt\n\n文件「报价.csv」的内容：\n😀'));
    expect(content, endsWith('😀\n…（内容过长已截断）'));
  });

  testWidgets('问题本身过长则保留原文和附件，缩短后可以正常发送', (tester) async {
    final prompt = '文' * 20001;
    await mount(tester);
    await choose(tester, '文本文件');
    text.text = prompt;
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(chip, findsOneWidget);
    expect(text.text, prompt);
    text.text = '总结';
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送消息'));
    await tester.pumpAndSettle();
    expect(sent.single.$1, contains('第二行：思考'));
    expect(chip, findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('移除待发图片清空状态并清理暂存', (tester) async {
    await mount(tester);
    await tester.tap(find.byTooltip('添加附件'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('attachment-source-选择图片')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('pending-attachment-chip')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('remove-attachment')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pending-attachment-chip')), findsNothing);
    expect(store.removals, 1, reason: '未发送的图片附件应清理暂存');
    expect(find.byTooltip('发送消息'), findsNothing, reason: '无输入无附件不可发送');
  });

  testWidgets('待发附件条有单一语义播报，移除按钮独立可聚焦', (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(tester);
    await tester.tap(find.byTooltip('添加附件'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('attachment-source-选择图片')));
    await tester.pumpAndSettle();

    // 读屏：图片缩略图与文件名合并播报为一个「待发送附件」节点。
    expect(find.bySemanticsLabel('待发送附件：验收发票.png'), findsOneWidget);
    // 移除按钮是独立焦点；去除外包 Tooltip 后只剩一层语义。
    expect(find.byTooltip('移除附件'), findsOneWidget);
    semantics.dispose();
  });
}

class _FakeTextSelector extends TextFileSelector {
  _FakeTextSelector(this.name, this.content);
  final String name;
  final String content;
  @override
  Future<SelectedTextFile?> select() async => SelectedTextFile(name, content);
}

class _PendingTextSelector extends TextFileSelector {
  final selection = Completer<SelectedTextFile?>();

  @override
  Future<SelectedTextFile?> select() => selection.future;
}
