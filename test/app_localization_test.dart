import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' hide Image;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/agent/agent_prompt.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/reminder_wording.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/update/release_history.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/quick_assist_app.dart';
import 'package:towork/shell/router.dart';

void main() {
  test('supported device preferences, Chinese variants and fallback', () {
    Locale resolve(List<Locale> locales) =>
        resolveAppLocale(locales, AppLocalizations.supportedLocales);
    expect(
      resolve([const Locale('fr'), const Locale('en', 'GB')]),
      const Locale('en'),
    );
    expect(resolve([const Locale('zh', 'TW')]), const Locale('zh'));
    expect(
      resolve([const Locale('ja', 'JP'), const Locale('en')]),
      const Locale('ja'),
    );
    expect(resolve([const Locale('de')]), const Locale('zh'));
    final legacy = const AppPreferences().toJson()..remove('language');
    expect(AppPreferences.fromJson(legacy, version: 1).language, 'system');
    expect(AgentPrompt.policy(replyLanguage: 'en'), contains('英语'));
    expect(AgentPrompt.policy(replyLanguage: 'ja'), contains('默认使用日语'));
    final japanese = reminderWording('ja');
    expect(japanese.task, 'タスクのリマインダー');
    expect(
      japanese.format(DateTime(2026, 11, 21), 1, 2, ['提出']),
      contains('11月21日の期限は1件、前日までの未完了は2件です。提出。'),
    );
    final digest = reminderWording('en');
    expect(digest.task, 'Task reminder');
    expect(
      digest.format(DateTime(2026, 11, 20), 1, 2, ['设置']),
      contains('1 due, 2 overdue. 设置.'),
    );
  });
  test(
    'destructive copy keeps the count, plural and irreversible action',
    () async {
      for (final language in ['en', 'zh', 'ja']) {
        final l = await AppLocalizations.delegate.load(Locale(language));
        final label = l.deletesAllMemoriesIncludingAiExtractedAnd;
        final warning = {
          'en': 'cannot be undone',
          'zh': '不可撤销',
          'ja': '元に戻せません',
        }[language]!;
        for (final n in [1, 12]) {
          expect(label(n), contains('$n'));
          expect(label(n), contains(warning));
        }
        if (language == 'en') {
          expect(label(1), contains('1 memory.'));
          expect(label(12), contains('12 memories.'));
        }
        expect(l.noMemoriesYet, isNot(l.noMatchingMemories));
        expect(l.noTasks, isNot(l.noMatchingTasks));
        expect(
          l.voiceInputFailedRetry,
          isNot(l.voiceInputFailedYourTranscriptIsSaved),
        );
      }
    },
  );

  test('all catalogs contain the full template and argument names', () {
    Map<String, dynamic> read(String lang) =>
        jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync())
            as Map<String, dynamic>;
    final template = read('en');
    final keys = template.keys.where((key) => !key.startsWith('@')).toSet();
    for (final lang in ['zh', 'ja']) {
      final catalog = read(lang);
      expect(catalog.keys.where((key) => !key.startsWith('@')).toSet(), keys);
      for (final key in keys) {
        final translated = catalog[key] as String;
        expect(translated.trim(), isNotEmpty, reason: '$lang/$key');
        final expected = template['@$key']?['placeholders'] as Map?;
        expect(
          RegExp(r'\{(\w+)(?:\}|,)')
              .allMatches(translated)
              .map((m) => m[1])
              .toSet(),
          expected?.keys.toSet() ?? <String>{},
          reason: '$lang/$key',
        );
      }
    }
  });
  test(
    'online history retains bundled Japanese for matching source content',
    () {
      final source =
          jsonDecode(File('website/changelog.json').readAsStringSync()) as List;
      final bundled = ReleaseHistoryEntry.parse(source);
      expect(
        bundled.every(
          (entry) => entry.titleJa != null && entry.notesJa != null,
        ),
        isTrue,
      );
      final oldFeed = Map<String, dynamic>.from(source.first as Map)
        ..remove('titleJa')
        ..remove('notesJa');
      final restored = ReleaseHistoryEntry.parse([
        oldFeed,
      ], bundled: bundled).single;
      expect(restored.titleFor('ja'), bundled.first.titleJa);
      expect(restored.notesFor('ja'), bundled.first.notesJa);
      final changed = ReleaseHistoryEntry.parse([
        {
          ...oldFeed,
          'notes': ['変更'],
        },
      ], bundled: bundled);
      expect(changed.single.notesJa, isNull);
    },
  );
  testWidgets(
    'appearance switches a live route and Quick Ask restores the same selection',
    (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
      final container = ProviderContainer(
        overrides: [
          initialAppLocationProvider.overrideWithValue(AppRoutes.appearance),
        ],
      );
      Future<void> show(Widget widget) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(container: container, child: widget),
        );
        await tester.pumpAndSettle();
      }

      try {
        await show(const ToWorkApp());
        expect(find.text('Appearance'), findsOneWidget);
        await tester.tap(find.text('简体中文'));
        await tester.pumpAndSettle();
        expect(find.text('外观'), findsOneWidget);
        expect(container.read(appPreferencesSnapshotProvider).language, 'zh');
        await tester.tap(find.text('日本語'));
        await tester.pumpAndSettle();
        expect(find.text('言語'), findsOneWidget);
        expect(container.read(appPreferencesSnapshotProvider).language, 'ja');
        expect(speechLocale, 'ja-JP');
        expect(matchesReportHeading('## 今期の概要', (s) => s.overview), isTrue);
        await tester.tap(find.text('English'));
        await tester.pumpAndSettle();
        expect(find.text('Language'), findsOneWidget);
        expect(container.read(appPreferencesSnapshotProvider).language, 'en');
        tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
        await tester.pumpAndSettle();
        expect(find.text('Appearance'), findsOneWidget);
        await show(
          QuickAssistApp(
            home: Builder(
              builder: (ctx) => Text(
                '${ctx.strings.addStep} / ${ctx.strings.tasks(1)} / ${ctx.strings.tasks(2)}',
              ),
            ),
          ),
        );
        expect(find.text('Add step / 1 task / 2 tasks'), findsOneWidget);
        expect(speechLocale, 'en-US');
        await container.read(appPreferencesControllerProvider).save({
          'language': 'system',
        });
        await tester.pumpAndSettle();
        expect(speechLocale, 'zh-CN');
        tester.platformDispatcher.localesTestValue = const [Locale('ja', 'JP')];
        await tester.pumpAndSettle();
        expect(find.text('ステップを追加 / タスク1件 / タスク2件'), findsOneWidget);
        expect(speechLocale, 'ja-JP');
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        tester.platformDispatcher.clearLocalesTestValue();
        container.dispose();
      }
    },
  );
}
