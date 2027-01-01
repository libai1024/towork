import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/app_preferences_provider.dart';
import '../../app/routes.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../core/widgets/sheet_form_guard.dart';
import '../../core/widgets/app_field_label.dart';
import '../../core/widgets/app_pressable.dart';
import '../../core/widgets/app_toast.dart';
import '../../domain/settings/app_preferences.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import 'widgets/settings_shared.dart';

/// 设置行里的一句话摘要。
String assistantPreferencesSummary(AppPreferences preferences) {
  final parts = [
    if (preferences.customInstructions.trim().isNotEmpty)
      strings.instructionsAdded,
    if (preferences.speechVocabulary.isNotEmpty)
      strings.vocabularyWords(preferences.speechVocabulary.length),
  ];
  return parts.isEmpty
      ? strings.notSetAssistantpreferencessummary
      : parts.join(' ');
}

/// 助手偏好：写给助手的长期说明与常用词。
///
/// 两者都随每轮对话带给模型（见 `AgentPrompt.turn`）：说明是偏好，不能覆盖
/// 写入权限等规则；常用词帮助纠正语音转写里读音相近的专有名词。
class AssistantPreferencesPage extends ConsumerStatefulWidget {
  const AssistantPreferencesPage({super.key});

  @override
  ConsumerState<AssistantPreferencesPage> createState() =>
      _AssistantPreferencesPageState();
}

class _AssistantPreferencesPageState
    extends ConsumerState<AssistantPreferencesPage> {
  late final TextEditingController _instructions;
  final _word = TextEditingController();
  final _wordFocus = FocusNode();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _instructions = TextEditingController(
      text: ref.read(appPreferencesSnapshotProvider).customInstructions,
    );
  }

  @override
  void dispose() {
    _instructions.dispose();
    _word.dispose();
    _wordFocus.dispose();
    super.dispose();
  }

  bool get _edited =>
      _word.text.trim().isNotEmpty ||
      _instructions.text.trim() !=
          ref.read(appPreferencesSnapshotProvider).customInstructions;

  String? _wordProblem(String word, List<String> words) {
    final String? problem;
    if (word.isEmpty) {
      problem = null;
    } else if (word.length > AppPreferences.maxVocabularyLength) {
      problem = context.strings.eachTermCanHaveUpToCharacters(
        AppPreferences.maxVocabularyLength,
      );
    } else if (words.any((w) => w.toLowerCase() == word.toLowerCase())) {
      problem = context.strings.isAlreadyInTheList(word);
    } else if (words.length >= AppPreferences.maxVocabulary) {
      problem = context.strings.limitTermsRemoveAnUnusedTermFirst(
        AppPreferences.maxVocabulary,
      );
    } else {
      problem = null;
    }
    return problem;
  }

  Future<void> _saveInstructions() async {
    if (_saving) return;
    final word = _word.text.trim();
    final words = ref.read(appPreferencesSnapshotProvider).speechVocabulary;
    final problem = _wordProblem(word, words);
    if (problem != null) {
      AppToast.show(context, message: problem);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    final text = _instructions.text.trim();
    final saved = await savePreferences(context, ref, {
      'custom_instructions': text,
      if (word.isNotEmpty) 'speech_vocabulary': [...words, word],
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved) {
      _instructions.text = text;
      if (_word.text.trim() == word) _word.clear();
      AppToast.show(
        context,
        message: context.strings.savedAppliesFromTheNextChat,
      );
    }
  }

  Future<void> _addWord() async {
    if (_saving) return;
    final word = _word.text.trim();
    final words = ref.read(appPreferencesSnapshotProvider).speechVocabulary;
    final problem = _wordProblem(word, words);
    if (word.isEmpty) return;
    if (problem != null) {
      AppToast.show(context, message: problem);
      return;
    }
    final saved = await _saveWords([...words, word]);
    if (!mounted || !saved || _word.text.trim() != word) return;
    _word.clear();
    _wordFocus.requestFocus();
  }

  Future<bool> _saveWords(List<String> words) async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      return await savePreferences(context, ref, {'speech_vocabulary': words});
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeWord(String word) async {
    await _saveWords([
      for (final item
          in ref.read(appPreferencesSnapshotProvider).speechVocabulary)
        if (item != word) item,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final preferences = ref.watch(appPreferencesSnapshotProvider);
    ref.listen(
      appPreferencesSnapshotProvider.select((p) => p.customInstructions),
      (previous, next) {
        if (_instructions.text.trim() == previous) _instructions.text = next;
      },
    );
    final words = preferences.speechVocabulary;
    final changed = _edited;
    final caption = AppTextStyles.footnote.copyWith(color: c.labelSecondary);

    return SheetFormGuard(
      allowCleanPop:
          Theme.of(context).platform == TargetPlatform.iOS &&
          Navigator.canPop(context),
      isSaving: () => _saving,
      hasChanges: () => _edited,
      onClose: () => context.popOrGo(AppRoutes.settings),
      child: Scaffold(
        backgroundColor: c.bgGround,
        body: SafeArea(
          child: Column(
            children: [
              SettingsNavBar(
                title: context.strings.assistantPreferences,
                onBack: () => Navigator.of(context).maybePop(),
                actions: [
                  WorkspaceToolbarGroup(
                    children: [
                      WorkspaceToolbarAction(
                        key: const ValueKey('save-assistant-instructions'),
                        label: _word.text.trim().isEmpty
                            ? context.strings.saveInstructions
                            : context.strings.save,
                        icon: LucideIcons.check,
                        onTap: changed && !_saving ? _saveInstructions : null,
                      ),
                    ],
                  ),
                ],
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.pageHorizontal,
                        4,
                        AppSpacing.pageHorizontal,
                        16,
                      ),
                      children: [
                        AppFieldLabel(
                          label: context.strings.customInstructions,
                          child: TextField(
                            key: const ValueKey('assistant-instructions'),
                            controller: _instructions,
                            onTapOutside: (_) =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            enabled: !_saving,
                            minLines: 2,
                            maxLines: 10,
                            maxLength: AppPreferences.maxInstructionLength,
                            textInputAction: TextInputAction.newline,
                            decoration: InputDecoration(
                              hintText: context.strings.eGReplyInEnglish,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: AppFieldLabel(
                                label: context.strings.vocabulary,
                                child: TextField(
                                  key: const ValueKey('assistant-word-input'),
                                  controller: _word,
                                  focusNode: _wordFocus,
                                  maxLength: AppPreferences.maxVocabularyLength,
                                  textInputAction: TextInputAction.done,
                                  decoration: InputDecoration(
                                    counterText: '',
                                    hintText: context
                                        .strings
                                        .personProjectOrProductName,
                                  ),
                                  onChanged: (_) => setState(() {}),
                                  onSubmitted: (_) => _addWord(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            WorkspaceToolbarAction(
                              key: const ValueKey('assistant-word-add'),
                              label: context.strings.addBuild,
                              icon: LucideIcons.plus,
                              onTap: _word.text.trim().isEmpty
                                  ? null
                                  : _addWord,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.strings.speechVocabulary(
                            words.length,
                            AppPreferences.maxVocabulary,
                          ),
                          style: caption,
                        ),
                        if (words.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (final word in words)
                                  _WordChip(
                                    key: ValueKey('assistant-word-$word'),
                                    word: word,
                                    onRemove: () => _removeWord(word),
                                  ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 14),
                        Text(
                          context.strings.whatTheModelReceives,
                          style: AppTextStyles.body.copyWith(
                            color: c.labelPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.strings.eachRequestIncludesTheTimeYourName,
                          style: caption,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WordChip extends StatelessWidget {
  const _WordChip({super.key, required this.word, required this.onRemove});

  final String word;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      decoration: ShapeDecoration(color: c.fill1, shape: const StadiumBorder()),
      padding: const EdgeInsets.only(left: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              word,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
            ),
          ),
          AppPressable(
            onTap: onRemove,
            semanticLabel: context.strings.deleteTerm(word),
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(LucideIcons.x, size: 14, color: c.labelSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
