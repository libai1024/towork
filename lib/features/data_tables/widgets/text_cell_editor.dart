part of 'field_editors.dart';

// ---------------------------------------------------------------------------
// text：多行输入
// ---------------------------------------------------------------------------

class _TextEditorSheet extends StatefulWidget {
  const _TextEditorSheet({
    this.current,
    this.onSave,
    required this.editingName,
  });

  final bool editingName;

  final String? current;
  final FutureOr<void> Function(String)? onSave;

  @override
  State<_TextEditorSheet> createState() => _TextEditorSheetState();
}

class _TextEditorSheetState extends State<_TextEditorSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current,
  );

  String? _error;

  void _save() {
    final limit = widget.editingName
        ? BusinessTableLimits.nameLength
        : BusinessTableLimits.textLength;
    // Cell text can include indentation, significant trailing spaces and
    // blank lines. Only table names are trimmed by the schema.
    final raw = _controller.text;
    final value = widget.editingName ? raw.trim() : raw;
    if (value.length > limit || value.contains('\u0000')) {
      setState(
        () => _error = value.length > limit
            ? context.strings.tableInputTooLong(limit)
            : context.strings.invalidContentOrFieldFormatCheckAnd,
      );
      return;
    }
    _saveField(context, value, widget.onSave);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            onChanged: (value) {
              _markChanged(context, value != (widget.current ?? ''));
              if (_error != null) setState(() => _error = null);
            },
            minLines: 2,
            maxLines: 5,
            style: AppTextStyles.body.copyWith(color: c.labelPrimary),
            cursorColor: c.brand,
            decoration: InputDecoration(
              hintText: context.strings.enterText,
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            children: [
              AppButton(
                label: context.strings.cancel,
                type: AppButtonType.ghost,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              AppButton(label: context.strings.save, onPressed: _save),
            ],
          ),
        ],
      ),
    );
  }
}
