part of 'chat_input_bar.dart';

extension _ChatAttachmentChip on _ChatInputBarState {
  /// 待发附件条：图片缩略图或文件图标 + 名称 + 移除。
  /// 读屏播报为单一「待发送附件：名称」节点，移除按钮单独可聚焦。
  Widget _attachmentChip(AppColors c) {
    final draft = _attachment!;
    final preview = draft.preview;
    final label = draft.image?.displayName ?? draft.text!.name;
    final file = draft.text;
    final warning = file == null
        ? null
        : _TextAttachment(
            file,
            widget.controller.text.trim(),
            context.strings,
          ).warning;
    final description = context.strings.attachmentToSend(label);
    return Padding(
      key: const ValueKey('pending-attachment-chip'),
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
      child: Semantics(
        container: true,
        label: warning == null ? description : '$description\n$warning',
        child: Row(
          children: [
            if (preview != null)
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(
                    preview,
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                ),
              )
            else
              ExcludeSemantics(
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: c.fill1,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    LucideIcons.fileText,
                    size: 20,
                    color: c.labelSecondary,
                  ),
                ),
              ),
            const SizedBox(width: 8),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                    if (warning != null)
                      Text(
                        warning,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          color: c.accentText,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // IconButton 自带 tooltip 语义，不再外包一层重复的 Tooltip。
            IconButton(
              key: const ValueKey('remove-attachment'),
              tooltip: context.strings.removeAttachment,
              onPressed: _submitting ? null : _removeAttachment,
              icon: Icon(LucideIcons.x, size: 16, color: c.labelSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
