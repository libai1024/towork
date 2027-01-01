import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../domain/models/todo.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../widgets/app_button.dart';
import '../widgets/app_chip.dart';
import 'todo_editor_controls.dart';

class TodoTagsEditor extends StatelessWidget {
  const TodoTagsEditor({
    super.key,
    required this.todo,
    required this.controller,
    required this.onAdd,
    required this.onRemove,
  });

  final Todo todo;
  final TextEditingController controller;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return TodoEditorBox(
      children: [
        if (todo.tags.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in todo.tags)
                AppChip(
                  label: '#$tag',
                  icon: LucideIcons.x,
                  onTap: () => onRemove(tag),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                onSubmitted: (_) => onAdd(),
                decoration: InputDecoration(hintText: context.strings.tagName),
              ),
            ),
            AppButton(
              label: context.strings.addBuild,
              type: AppButtonType.ghost,
              onPressed: onAdd,
            ),
          ],
        ),
      ],
    );
  }
}
