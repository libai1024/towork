import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/capture/quick_capture_service.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/core/capture/quick_capture_sheet.dart';
import 'package:towork/core/capture/todo_quick_capture_button.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/fake_speech.dart';

void main() {
  late FakeSpeechInput speech;
  setUp(() => speech = FakeSpeechInput());
  tearDown(() => speech.bus.close());

  Future<void> mount(
    WidgetTester tester,
    Widget child, {
    String lang = 'en',
  }) async {
    await tester.binding.setSurfaceSize(const Size(380, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          speechInputProvider.overrideWithValue(speech),
          captureTimeZoneProvider.overrideWithValue(() async => 'Asia/Taipei'),
        ],
        child: MaterialApp(
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
          theme: AppTheme.light,
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final cancel = find.byKey(const ValueKey('quick-capture-cancel-btn'));
  final finish = find.byKey(const ValueKey('quick-capture-finish-btn'));

  testWidgets('long press keeps the microphone open only until pointer up', (
    tester,
  ) async {
    await mount(tester, const TodoQuickCaptureButton());
    final pointer = await tester.startGesture(
      tester.getCenter(find.byType(TodoQuickCaptureButton)),
    );
    await tester.pump(const Duration(milliseconds: 560));
    await tester.pumpAndSettle();
    expect(find.byType(QuickCaptureSheet), findsOneWidget);
    expect(speech.starts, hasLength(1));
    expect(speech.stops, isEmpty);
    expect(speech.cancels, isEmpty);
    final id = speech.starts.single;
    expect(find.textContaining('Release'), findsOneWidget);
    await pointer.up();
    await tester.pumpAndSettle();
    expect(speech.stops, [id]);
    expect(find.text('Transcribing audio'), findsOneWidget);
    expect(finish, findsNothing);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    speech.emit(id, SpeechEventKind.finalResult, text: 'do not save');
    await tester.pumpAndSettle();
    expect(find.text('do not save'), findsNothing);
  });

  testWidgets(
    'release before the first visible frame never starts the microphone',
    (tester) async {
      final signal = QuickCaptureHoldSignal()..release();
      addTearDown(signal.dispose);
      await mount(
        tester,
        QuickCaptureSheet(autoStartVoice: true, holdSignal: signal),
      );
      expect(speech.preparations, 0);
      expect(speech.starts, isEmpty);
      expect(
        find.byKey(const ValueKey('quick-capture-text-input')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'cancelling the active pointer drops the partial without a stop or save',
    (tester) async {
      await mount(tester, const TodoQuickCaptureButton());
      final pointer = await tester.startGesture(
        tester.getCenter(find.byType(TodoQuickCaptureButton)),
      );
      await tester.pump(const Duration(milliseconds: 540));
      await tester.pumpAndSettle();
      final id = speech.starts.single;
      speech.emit(id, SpeechEventKind.partial, text: 'cancel this');
      await tester.pump();
      await pointer.cancel();
      await tester.pumpAndSettle();
      expect(speech.stops, isEmpty);
      expect(speech.cancels, contains(id));
      expect(find.textContaining('cancel this'), findsNothing);
      expect(
        find.byKey(const ValueKey('quick-capture-result-card')),
        findsNothing,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(QuickCaptureSheet), findsNothing);
      expect(find.byType(TodoQuickCaptureButton), findsOneWidget);
    },
  );

  for (final lang in ['zh', 'en', 'ja']) {
    testWidgets(
      'tap capture reports preparation, recording and decoding separately ($lang)',
      (tester) async {
        speech.capabilities = SpeechCapabilities(
          available: true,
          authorized: true,
          locales: const ['zh-CN', 'ja-JP', 'en-US'],
          onDeviceSupported: true,
        );
        speech.startListening = false;
        await mount(
          tester,
          const QuickCaptureSheet(autoStartVoice: true),
          lang: lang,
        );
        final l = tester.element(find.byType(QuickCaptureSheet)).strings;
        final id = speech.starts.single;
        expect(find.text(l.preparingMicrophone), findsOneWidget);
        expect(finish, findsNothing);
        expect(find.textContaining('Saved offline'), findsNothing);
        speech.emit(id, SpeechEventKind.listening);
        await tester.pump();
        expect(find.text(l.recording), findsOneWidget);
        expect(find.textContaining(l.quickCaptureListeningHint), findsNothing);
        await tester.tap(finish);
        await tester.pumpAndSettle();
        expect(speech.stops, [id]);
        expect(find.text(l.transcribingAudio), findsOneWidget);
        expect(finish, findsNothing);
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('quick-capture-result-card')),
          findsNothing,
        );
      },
    );
  }
}
