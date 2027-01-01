import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/workspace_clock.dart';
import '../../../domain/local_calendar.dart';
import '../../../core/widgets/sheet_composer.dart';
import '../../../core/widgets/workspace_action_menu.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../domain/models/models.dart';
import 'memory_dates.dart';
import 'memory_kind_label.dart';

/// 编辑/手动新增弹层结果（08-memory.md §5.4、§8.4、FC4 D4）。
class MemoryDraft {
  const MemoryDraft({
    required this.content,
    required this.type,
    this.customTypeId,
    this.occurredAt,
    this.expiresAt,
    this.pinned = false,
  });

  final String content;
  final MemoryType type;
  final String? customTypeId;
  final DateTime? occurredAt;
  final DateTime? expiresAt;
  final bool pinned;
}

/// 编辑（existing != null）或新增记忆（existing == null）底部 Sheet。
///
/// 演示模式不传 [onSave]，保存即弹出草稿由调用方同步落库；
/// 生产模式传入 [onSave]：弹层等待持久化结果，返回 false（保存失败）时
/// 保留弹层与已输入内容，返回 true 才关闭并回传草稿。
Future<MemoryDraft?> showMemoryEditSheet(
  BuildContext context, {
  MemoryEntry? existing,
  List<MemoryKind> kinds = MemoryKind.builtIn,
  String? initialKindId,
  Future<bool> Function(MemoryDraft draft)? onSave,
}) {
  return AppSheet.show<MemoryDraft>(
    context,
    guarded: true,
    compactForKeyboard: true,
    child: _MemoryEditForm(
      existing: existing,
      kinds: kinds,
      initialKindId: initialKindId,
      onSave: onSave,
    ),
  );
}

class _MemoryEditForm extends ConsumerStatefulWidget {
  const _MemoryEditForm({
    this.existing,
    required this.kinds,
    this.initialKindId,
    this.onSave,
  });

  final MemoryEntry? existing;
  final List<MemoryKind> kinds;
  final String? initialKindId;
  final Future<bool> Function(MemoryDraft draft)? onSave;

  @override
  ConsumerState<_MemoryEditForm> createState() => _MemoryEditFormState();
}

class _MemoryEditFormState extends ConsumerState<_MemoryEditForm> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.existing?.content ?? '',
  );
  late final MemoryKind _initialKind = memoryEditorKind(
    widget.kinds,
    existing: widget.existing,
    initialKindId: widget.initialKindId,
  );
  late MemoryKind _kind = _initialKind;
  late final MemoryType _initialType =
      _initialKind.semanticType ?? widget.existing?.type ?? MemoryType.fact;
  late MemoryType _type = _initialType;
  late DateTime? _occurredAt = widget.existing?.occurredAt;
  late DateTime? _expiresAt = widget.existing?.expiresAt;
  bool _saving = false;
  late bool _pinned = widget.existing?.pinned ?? false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = ref.read(workspaceNowProvider)().toLocal();
    final current = _expiresAt;
    final future = current != null && current.isAfter(now) ? current : null;
    // A new date expires at local midnight. Today is only valid for an
    // existing, still-future timestamp whose exact time we can retain.
    final first = dayOnly(
      now,
      offset: future != null && isSameDay(future, now) ? 0 : 1,
    );
    final initial = future == null ? dayOnly(now, offset: 30) : dayOnly(future);
    final limit = DateTime(now.year + 5, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      currentDate: now,
      initialDate: initial,
      firstDate: first,
      lastDate: initial.isAfter(limit) ? initial : limit,
    );
    if (!mounted ||
        picked == null ||
        (future != null && isSameDay(picked, future))) {
      return;
    }
    setState(() => _expiresAt = picked);
  }

  Future<void> _pickOccurredDate() async {
    final now = ref.read(workspaceNowProvider)().toLocal();
    final current = _occurredAt?.toLocal();
    final initial = current == null ? dayOnly(now) : dayOnly(current);
    final first = DateTime(1970, 1, 1);
    final limit = DateTime(now.year + 5, 12, 31);
    final picked = await showDatePicker(
      context: context,
      currentDate: now,
      initialDate: initial.isBefore(first)
          ? first
          : (initial.isAfter(limit) ? limit : initial),
      firstDate: first,
      lastDate: initial.isAfter(limit) ? initial : limit,
    );
    if (!mounted || picked == null) return;
    setState(() => _occurredAt = picked);
  }

  MemoryDraft get _draft => MemoryDraft(
    content: _controller.text.trim(),
    type: _type,
    customTypeId: _kind == _initialKind && widget.existing != null
        ? widget.existing!.customTypeId
        : _kind.isBuiltIn
        ? null
        : _kind.id,
    pinned: _pinned,
    occurredAt: _occurredAt,
    expiresAt: _expiresAt,
  );

  Future<void> _submit() async {
    if (_saving || _controller.text.trim().isEmpty) return;
    final onSave = widget.onSave;
    if (onSave == null) {
      AppSheet.finish(context, _draft);
      return;
    }
    setState(() => _saving = true);
    final saved = await onSave(_draft);
    if (!mounted) return;
    if (saved) {
      AppSheet.finish(context, _draft);
    } else {
      // 保存失败：弹层保留，已输入内容不动，等待用户修改后重试。
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetComposer(
      title: widget.existing == null
          ? context.strings.newMemory
          : context.strings.editMemory,
      hint: context.strings.memoryContent,
      controller: _controller,
      autofocus: widget.existing == null,
      multiline: true,
      maxLines: 6,
      action: context.strings.save,
      isSaving: () => _saving,
      hasChanges: () =>
          _controller.text != (widget.existing?.content ?? '') ||
          _kind != _initialKind ||
          _pinned != (widget.existing?.pinned ?? false) ||
          _type != _initialType ||
          _occurredAt != widget.existing?.occurredAt ||
          _expiresAt != widget.existing?.expiresAt,
      onCommit: _submit,
      tools: [
        SheetChoice(
          icon: LucideIcons.tag,
          label: context.strings.memoryType,
          value: _kind.displayLabel,
          onOpen: (anchor) async {
            final next = await showWorkspaceActionMenu<MemoryKind>(
              anchor,
              selected: _kind,
              items: [
                for (final k in widget.kinds)
                  (value: k, label: k.displayLabel, icon: LucideIcons.tag),
              ],
            );
            if (mounted && next != null) {
              setState(() {
                _kind = next;
                _type = next.semanticType ?? _type;
              });
            }
          },
        ),
        SheetChoice(
          icon: _pinned ? LucideIcons.pin : LucideIcons.pinOff,
          label: context.strings.standingMemory,
          value: _pinned ? context.strings.yes : context.strings.no,
          onOpen: (_) async => setState(() => _pinned = !_pinned),
        ),
        SheetChoice(
          icon: LucideIcons.clock,
          label: context.strings.memoryOccurredAtLabel,
          value: _occurredAt == null
              ? context.strings.memoryOccurredUnknown
              : memoryDate(context.strings, _occurredAt!),
          onOpen: (anchor) async {
            final custom = await showWorkspaceActionMenu<bool>(
              anchor,
              selected: _occurredAt != null,
              items: [
                (
                  value: false,
                  label: context.strings.memoryOccurredUnknown,
                  icon: LucideIcons.circleHelp,
                ),
                (
                  value: true,
                  label: context.strings.customDate,
                  icon: LucideIcons.calendar,
                ),
              ],
            );
            if (custom == null || !mounted) return;
            if (custom) {
              await _pickOccurredDate();
            } else {
              setState(() => _occurredAt = null);
            }
          },
        ),
        SheetChoice(
          icon: LucideIcons.calendar,
          label: context.strings.memoryRetention,
          value: _expiresAt == null
              ? context.strings.longTerm
              : memoryExpiry(
                  context.strings,
                  _expiresAt!,
                  ref.watch(workspaceClockProvider).now,
                ),
          onOpen: (anchor) async {
            final custom = await showWorkspaceActionMenu<bool>(
              anchor,
              selected: _expiresAt != null,
              items: [
                (
                  value: false,
                  label: context.strings.longTerm,
                  icon: LucideIcons.infinity,
                ),
                (
                  value: true,
                  label: context.strings.customDate,
                  icon: LucideIcons.calendar,
                ),
              ],
            );
            if (custom == null || !mounted) return;
            if (custom) {
              await _pickDate();
            } else {
              setState(() => _expiresAt = null);
            }
          },
        ),
      ],
    );
  }
}
